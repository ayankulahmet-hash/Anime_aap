import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/core/theme/app_colors.dart';
import 'package:arigato/screens/main_shell.dart';
import 'package:arigato/widgets/ui_state_widgets.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'app_language': 'kk'});
    await localeNotifier.setLanguage('kk');
  });

  Widget wrapWithMaterial(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: child,
      ),
    );
  }

  group('Six UI States Tests', () {
    testWidgets('1. AppLoadingState renders red spinner and localized text', (tester) async {
      await localeNotifier.setLanguage('kk');
      await tester.pumpWidget(wrapWithMaterial(const AppLoadingState()));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final cpi = tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
      expect(cpi.color, equals(AppColors.accentRed));
      expect(find.text('Деректер жүктелуде... Күте тұрыңыз'), findsOneWidget);

      // Switch to Russian
      await localeNotifier.setLanguage('ru');
      await tester.pumpWidget(wrapWithMaterial(const AppLoadingState()));
      expect(find.text('Загружаем данные... Пожалуйста, подождите'), findsOneWidget);

      // Switch to English
      await localeNotifier.setLanguage('en');
      await tester.pumpWidget(wrapWithMaterial(const AppLoadingState()));
      expect(find.text('Loading... Please wait'), findsOneWidget);
    });

    testWidgets('2. AppSuccessSnackBar renders floating elevated snackbar with green check', (tester) async {
      bool actionTriggered = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    AppSuccessSnackBar.show(
                      context,
                      message: 'Аниме сақталғандар тізіміне қосылды',
                      actionLabel: 'Тізімді ашу',
                      onAction: () => actionTriggered = true,
                    );
                  },
                  child: const Text('Show'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show'));
      await tester.pump(); // Start animation
      await tester.pump(const Duration(milliseconds: 500)); // Visible

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Аниме сақталғандар тізіміне қосылды'), findsOneWidget);
      expect(find.text('Тізімді ашу'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

      final icon = tester.widget<Icon>(find.byIcon(Icons.check_circle_rounded));
      expect(icon.color, equals(AppColors.success));

      await tester.tap(find.text('Тізімді ашу'));
      expect(actionTriggered, isTrue);
    });

    testWidgets('3. AppErrorState maps exceptions and renders red border and retry button', (tester) async {
      await localeNotifier.setLanguage('kk');

      // Test Exception Mapper
      expect(mapExceptionToErrorType(const SocketException('Failed host lookup')), equals(AppErrorType.network));
      expect(mapExceptionToErrorType(Exception('404 not found')), equals(AppErrorType.notFound));
      expect(mapExceptionToErrorType(Exception('500 server error')), equals(AppErrorType.serverUnreachable));
      expect(mapExceptionToErrorType(Exception('no audio stream')), equals(AppErrorType.audioUnavailable));
      expect(mapExceptionToErrorType(Exception('something unexpected')), equals(AppErrorType.generic));

      bool retried = false;
      await tester.pumpWidget(
        wrapWithMaterial(
          AppErrorState(
            type: AppErrorType.network,
            onRetry: () => retried = true,
          ),
        ),
      );

      expect(find.text('Интернет байланысын тексеріңіз'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);

      final icon = tester.widget<Icon>(find.byIcon(Icons.error_outline_rounded));
      expect(icon.color, equals(AppColors.accentRed));
      expect(icon.size, equals(48));

      // Retry button
      await tester.tap(find.text('Қайта көру'));
      expect(retried, isTrue);
    });

    testWidgets('4. AppEmptyState renders 64dp icon, title, description, and CTA button', (tester) async {
      bool ctaPressed = false;

      await tester.pumpWidget(
        wrapWithMaterial(
          AppEmptyState(
            icon: Icons.bookmark_border_rounded,
            title: 'Сақталған аниме жоқ',
            description: 'Бұл жер әзірге бос. Ұнаған анимені сақтап қойыңыз.',
            ctaLabel: 'Басты бетке өту',
            onCta: () => ctaPressed = true,
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byIcon(Icons.bookmark_border_rounded));
      expect(icon.size, equals(64));
      expect(icon.color, equals(AppColors.textSecondary));

      expect(find.text('Сақталған аниме жоқ'), findsOneWidget);
      expect(find.text('Бұл жер әзірге бос. Ұнаған анимені сақтап қойыңыз.'), findsOneWidget);
      expect(find.text('Басты бетке өту'), findsOneWidget);

      await tester.tap(find.text('Басты бетке өту'));
      expect(ctaPressed, isTrue);
    });

    testWidgets('5. AppConfirmationDialog displays alert with red confirm action', (tester) async {
      bool? dialogResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () async {
                    dialogResult = await AppConfirmationDialog.show(
                      context,
                      title: 'Тізімді тазарту',
                      message: 'Сақталғандар мен көру тарихын тазартуды растайсыз ба?',
                      confirmLabel: 'Иә, тазарту',
                    );
                  },
                  child: const Text('Open Dialog'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Тізімді тазарту'), findsOneWidget);
      expect(find.text('Бас тарту'), findsOneWidget);
      expect(find.text('Иә, тазарту'), findsOneWidget);

      await tester.tap(find.text('Иә, тазарту'));
      await tester.pumpAndSettle();

      expect(dialogResult, isTrue);
    });

    testWidgets('6. AppWarningBanner renders compact amber banner', (tester) async {
      await tester.pumpWidget(
        wrapWithMaterial(
          const AppWarningBanner(
            message: 'Бұл аниме әлі шығып жатыр. Тек шыққан бөлімдер көрсетілген.',
          ),
        ),
      );

      expect(find.text('Бұл аниме әлі шығып жатыр. Тек шыққан бөлімдер көрсетілген.'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      final icon = tester.widget<Icon>(find.byIcon(Icons.warning_amber_rounded));
      expect(icon.color, equals(AppColors.warning));
    });

    testWidgets('7. MainShell.switchToTab switches active tab notifier', (tester) async {
      MainShell.switchToTab(0);
      expect(MainShell.activeTabNotifier.value, equals(0));

      MainShell.switchToTab(1);
      expect(MainShell.activeTabNotifier.value, equals(1));

      MainShell.switchToTab(0);
      expect(MainShell.activeTabNotifier.value, equals(0));
    });
  });
}
