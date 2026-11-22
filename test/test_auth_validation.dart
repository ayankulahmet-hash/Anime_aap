import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/screens/auth_screen.dart';
import 'package:arigato/services/auth_service.dart';
import 'package:arigato/utils/auth_validators.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    await localeNotifier.setLanguage('kk');
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  group('Auth Validators - Email', () {
    test('Empty and whitespace-only email returns empty error', () {
      expect(validateEmail(null), equals(AppLocalizations.t('auth_error_email_empty')));
      expect(validateEmail(''), equals(AppLocalizations.t('auth_error_email_empty')));
      expect(validateEmail('   '), equals(AppLocalizations.t('auth_error_email_empty')));
    });

    test('Inner spaces in email return invalid format error', () {
      expect(validateEmail('user name@gmail.com'), equals(AppLocalizations.t('auth_error_email_invalid')));
      expect(validateEmail('user@ gmail.com'), equals(AppLocalizations.t('auth_error_email_invalid')));
    });

    test('Typo domains trigger typo hint error', () {
      final typoEmails = [
        'test@gmal.com',
        'test@gmai.com',
        'test@gmial.com',
        'test@gamil.com',
        'test@gmail.con',
        'test@gmail.ru',
        'test@gmail.co',
        'test@gmail',
      ];

      for (final email in typoEmails) {
        expect(
          validateEmail(email),
          equals(AppLocalizations.t('auth_error_email_typo')),
          reason: 'Failed for $email',
        );
      }
    });

    test('Non-gmail address rejected when gmailOnly is true', () {
      expect(validateEmail('test@yahoo.com'), equals(AppLocalizations.t('auth_error_email_invalid')));
      expect(validateEmail('test@mail.ru'), equals(AppLocalizations.t('auth_error_email_invalid')));
      expect(validateEmail('test@outlook.com'), equals(AppLocalizations.t('auth_error_email_invalid')));
    });

    test('Valid Gmail address passes (case-insensitive and trimmed)', () {
      expect(validateEmail('my.anime.fan@gmail.com'), isNull);
      expect(validateEmail('  USER.TEST+1@GMAIL.COM  '), isNull);
    });
  });

  group('Auth Validators - Password', () {
    test('Password shorter than 6 characters returns error', () {
      expect(validatePassword(null), isNotNull);
      expect(validatePassword('12345'), isNotNull);
      expect(validatePassword(''), isNotNull);
    });

    test('Password with 6 or more characters passes without trimming', () {
      expect(validatePassword('123456'), isNull);
      expect(validatePassword('  1234  '), isNull); // 8 characters, not trimmed
      expect(validatePassword('super_secret_p@ss!'), isNull);
    });
  });

  group('Auth Validators - Username', () {
    test('Username shorter than 3 characters returns error', () {
      expect(validateUsername(null), isNotNull);
      expect(validateUsername(''), isNotNull);
      expect(validateUsername('ab'), isNotNull);
      expect(validateUsername('  ab  '), isNotNull);
    });

    test('Username with invalid characters returns error', () {
      expect(validateUsername('user@123'), equals(AppLocalizations.t('auth_error_username_invalid')));
      expect(validateUsername('anime#fan!'), equals(AppLocalizations.t('auth_error_username_invalid')));
    });

    test('Valid username with letters (Latin/Cyrillic/Kazakh), numbers, and spaces passes', () {
      expect(validateUsername('Ayan'), isNull);
      expect(validateUsername('Айбек'), isNull);
      expect(validateUsername('Қазақ Аниме 01'), isNull);
      expect(validateUsername('Otaku 42'), isNull);
    });
  });

  group('LocalAuthService - Integration & Security', () {
    test('Initial state has no account and null currentUser', () async {
      final service = LocalAuthService();
      await service.init();

      expect(await service.hasAccount(), isFalse);
      expect(await service.getSavedAccountEmail(), isNull);
      expect(service.currentUser.value, isNull);
    });

    test('Registration creates salted hash in secure storage and AuthUser in currentUser', () async {
      final service = LocalAuthService();
      await service.register('OtakuHero', 'otaku@gmail.com', 'secret123');

      expect(await service.hasAccount(), isTrue);
      expect(await service.getSavedAccountEmail(), equals('otaku@gmail.com'));
      expect(service.currentUser.value, isNotNull);
      expect(service.currentUser.value!.username, equals('OtakuHero'));
      expect(service.currentUser.value!.email, equals('otaku@gmail.com'));
      expect(service.currentUser.value!.isLoggedIn, isTrue);

      // Verify secure storage does NOT contain plain text password
      const secureStorage = FlutterSecureStorage();
      final hash = await secureStorage.read(key: 'demo_auth_password_hash');
      final salt = await secureStorage.read(key: 'demo_auth_salt');
      expect(hash, isNotNull);
      expect(salt, isNotNull);
      expect(hash, isNot(contains('secret123')));
    });

    test('Registering same email throws alreadyRegistered', () async {
      final service = LocalAuthService();
      await service.register('User1', 'same@gmail.com', 'password123');

      expect(
        () => service.register('User2', 'same@gmail.com', 'different123'),
        throwsA(isA<AuthException>().having((e) => e.code, 'code', AuthException.alreadyRegistered)),
      );
    });

    test('Registering different email without forceOverwrite throws differentAccountExists', () async {
      final service = LocalAuthService();
      await service.register('User1', 'first@gmail.com', 'password123');

      expect(
        () => service.register('User2', 'second@gmail.com', 'password456'),
        throwsA(isA<AuthException>().having((e) => e.code, 'code', AuthException.differentAccountExists)),
      );

      // With forceOverwrite: true, succeeds and replaces account
      await service.register('User2', 'second@gmail.com', 'password456', forceOverwrite: true);
      expect(await service.getSavedAccountEmail(), equals('second@gmail.com'));
      expect(service.currentUser.value!.username, equals('User2'));
    });

    test('Login with no account throws noAccount', () async {
      final service = LocalAuthService();
      expect(
        () => service.login('ghost@gmail.com', 'password123'),
        throwsA(isA<AuthException>().having((e) => e.code, 'code', AuthException.noAccount)),
      );
    });

    test('Login with wrong password or wrong email throws generic wrongCredentials', () async {
      final service = LocalAuthService();
      await service.register('ValidUser', 'valid@gmail.com', 'mypassword');
      await service.logout();

      // Wrong email
      expect(
        () => service.login('wrong@gmail.com', 'mypassword'),
        throwsA(isA<AuthException>().having((e) => e.code, 'code', AuthException.wrongCredentials)),
      );

      // Wrong password
      expect(
        () => service.login('valid@gmail.com', 'wrongpassword'),
        throwsA(isA<AuthException>().having((e) => e.code, 'code', AuthException.wrongCredentials)),
      );

      // Correct credentials logs in
      await service.login('valid@gmail.com', 'mypassword');
      expect(service.currentUser.value, isNotNull);
      expect(service.currentUser.value!.username, equals('ValidUser'));
    });

    test('Logout clears currentUser but preserves account on device', () async {
      final service = LocalAuthService();
      await service.register('TestUser', 'stay@gmail.com', 'staypass');
      expect(service.currentUser.value, isNotNull);

      await service.logout();
      expect(service.currentUser.value, isNull);
      expect(await service.hasAccount(), isTrue);
      expect(await service.getSavedAccountEmail(), equals('stay@gmail.com'));
    });

    test('deleteProfile purges credentials and profile completely', () async {
      final service = LocalAuthService();
      await service.register('DeleteMe', 'delete@gmail.com', 'delpass');
      expect(await service.hasAccount(), isTrue);

      await service.deleteProfile();
      expect(service.currentUser.value, isNull);
      expect(await service.hasAccount(), isFalse);
      expect(await service.getSavedAccountEmail(), isNull);

      const secureStorage = FlutterSecureStorage();
      expect(await secureStorage.read(key: 'demo_auth_password_hash'), isNull);
      expect(await secureStorage.read(key: 'demo_auth_salt'), isNull);
    });
  });

  group('AuthScreen UI Widget Tests', () {
    Widget buildAuthScreen([bool initialIsSignUp = false]) {
      return MaterialApp(
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: const Color(0xFF000000),
        ),
        home: AuthScreen(initialIsSignUp: initialIsSignUp),
      );
    }

    testWidgets('Renders AuthScreen with Sign In tab selected by default', (tester) async {
      await tester.pumpWidget(buildAuthScreen(false));
      await tester.pumpAndSettle();

      // Check title and segmented buttons
      expect(find.text(AppLocalizations.t('auth_title_sign_in')), findsAtLeastNWidgets(1));
      expect(find.text(AppLocalizations.t('auth_title_sign_up')), findsOneWidget);

      // Username field should NOT be present in Sign In mode
      expect(find.text(AppLocalizations.t('auth_label_username')), findsNothing);

      // Demo note should be visible
      expect(find.text(AppLocalizations.t('auth_demo_note')), findsOneWidget);
    });

    testWidgets('Switching to Sign Up tab displays Username field and changes title', (tester) async {
      await tester.pumpWidget(buildAuthScreen(false));
      await tester.pumpAndSettle();

      // Tap Sign Up tab
      await tester.tap(find.text(AppLocalizations.t('auth_title_sign_up')));
      await tester.pumpAndSettle();

      // Username field should now be visible
      expect(find.text(AppLocalizations.t('auth_label_username')), findsOneWidget);
      expect(find.text(AppLocalizations.t('auth_title_sign_up')), findsAtLeastNWidgets(2));
    });

    testWidgets('Password visibility toggle toggles obscured state and icon', (tester) async {
      await tester.pumpWidget(buildAuthScreen(false));
      await tester.pumpAndSettle();

      // Initially visibility_off
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
      expect(find.byIcon(Icons.visibility_outlined), findsNothing);

      // Tap toggle
      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
      expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    });

    testWidgets('Submitting empty form triggers validation error message and snackbar', (tester) async {
      await tester.pumpWidget(buildAuthScreen(false));
      await tester.pumpAndSettle();

      // Tap submit button without entering anything
      final submitButton = find.widgetWithText(
        ElevatedButton,
        AppLocalizations.t('auth_btn_sign_in'),
      );
      await tester.ensureVisible(submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();

      // Email empty error should be visible
      expect(find.text(AppLocalizations.t('auth_error_email_empty')), findsAtLeastNWidgets(1));
    });
  });
}

