import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/data/bookmark_state.dart';
import 'package:arigato/screens/profile_screen.dart';
import 'package:arigato/screens/saved_screen.dart';
import 'package:arigato/screens/welcome_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await localeNotifier.setLanguage('kk');
  });

  test('AnimeModel JSON парсингі және displayTitle (kk/ru/en) дұрыс жұмыс істейді', () {
    final model = AnimeModel.fromJson(const {
      'id': 154587,
      'title': {
        'romaji': 'Sousou no Frieren',
        'english': "Frieren: Beyond Journey's End",
        'native': '葬送のフリーレン',
      },
      'averageScore': 93,
      'coverImage': {
        'extraLarge': 'https://cdn.myanimelist.net/images/anime/1015/138006l.jpg',
      },
      'genres': ['Adventure', 'Fantasy'],
    });

    expect(model.id, '154587');
    expect(model.titleRomaji, 'Sousou no Frieren');
    expect(model.titleEn, "Frieren: Beyond Journey's End");
    expect(model.titleNative, '葬送のフリーレン');
    expect(model.displayTitle('en'), "Frieren: Beyond Journey's End");
    expect(model.displayTitle('ru'), 'Провожающая в последний путь Фрирен');
    expect(model.displayTitle('kk'), 'Соңғы сапарға шығарып салушы Фрирен');
    expect(model.rating, 9.3);
  });

  test('AppLocalizations plurals, genres, formats, statuses және fallback дұрыс жұмыс істейді', () {
    expect(AppLocalizations.formatEpisodes(1, 'ru'), '1 серия');
    expect(AppLocalizations.formatEpisodes(2, 'ru'), '2 серии');
    expect(AppLocalizations.formatEpisodes(5, 'ru'), '5 серий');
    expect(AppLocalizations.formatEpisodes(12, 'ru'), '12 серий');
    expect(AppLocalizations.formatEpisodes(21, 'ru'), '21 серия');
    expect(AppLocalizations.formatEpisodes(12, 'kk'), '12 серия');
    expect(AppLocalizations.formatEpisodes(1, 'en'), '1 episode');
    expect(AppLocalizations.formatEpisodes(12, 'en'), '12 episodes');

    expect(AppLocalizations.displayGenre('Action', 'kk'), 'Экшен');
    expect(AppLocalizations.displayGenre('Action', 'ru'), 'Экшен');
    expect(AppLocalizations.displayGenre('Action', 'en'), 'Action');

    expect(AppLocalizations.displayStatus('RELEASING', 'kk'), 'Шығып жатыр');
    expect(AppLocalizations.displayStatus('RELEASING', 'ru'), 'Онгоинг');
    expect(AppLocalizations.displayStatus('RELEASING', 'en'), 'Releasing');

    expect(AppLocalizations.displayFormat('TV', langOverride: 'kk'), 'Сериал');
    expect(AppLocalizations.displayFormat('TV', langOverride: 'ru'), 'Сериал');
    expect(AppLocalizations.displayFormat('TV', langOverride: 'en'), 'TV Series');
  });

  testWidgets('SavedScreen бастапқыда бос күйде тұрады және тіл ауысқанда жаңарады',
      (tester) async {
    savedAnimeNotifier.value = const [];
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: localeNotifier,
        builder: (context, _) => const MaterialApp(
          home: SavedScreen(),
        ),
      ),
    );

    expect(find.text('Сақталғандар тізімі бос'), findsOneWidget);

    await localeNotifier.setLanguage('ru');
    await tester.pump();
    expect(find.text('Список избранного пуст'), findsOneWidget);

    await localeNotifier.setLanguage('en');
    await tester.pump();
    expect(find.text('Your Saved list is empty'), findsOneWidget);
  });

  testWidgets('WelcomeScreen негізгі мәтіндері мен батырмаларын көрсетеді',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: WelcomeScreen(),
      ),
    );

    expect(find.textContaining('Arigato Play-ге қош'), findsOneWidget);
    expect(find.text('Бастау'), findsOneWidget);
    expect(find.text('Менде тіркелгі бар (Кіру)'), findsOneWidget);
    expect(find.text('1000+ Аниме'), findsOneWidget);
    expect(find.text('QazDub дубляжы'), findsOneWidget);
  });

  testWidgets('ProfileScreen тіл ауыстырғышы тілді лезде өзгертеді және сақтайды',
      (tester) async {
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: localeNotifier,
        builder: (context, _) => const MaterialApp(
          home: ProfileScreen(),
        ),
      ),
    );

    expect(find.text('Қосымша тілі'), findsOneWidget);
    expect(find.text('Қазақша'), findsOneWidget);
    expect(find.text('Русский'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);

    await tester.ensureVisible(find.text('Русский'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();
    expect(localeNotifier.currentLanguage, 'ru');
    expect(find.text('Язык приложения'), findsOneWidget);

    await tester.ensureVisible(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(localeNotifier.currentLanguage, 'en');
    expect(find.text('App language'), findsOneWidget);
  });
}
