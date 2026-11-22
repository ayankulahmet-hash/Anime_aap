import '../core/localization/app_localizations.dart';
import '../data/bookmark_state.dart';

export '../data/bookmark_state.dart' show AnimeModel;

/// Ескі виджеттермен үйлесімділік үшін бірыңғай `AnimeModel` алиасы.
typedef Anime = AnimeModel;

/// "Көруді жалғастыру" элементі.
class ContinueWatchingItem {
  const ContinueWatchingItem({
    required this.anime,
    required this.episode,
    required this.thumbnailUrl,
    required this.progress,
  });

  final AnimeModel anime;
  final int episode;
  final String thumbnailUrl;

  /// 0.0 — 1.0 аралығында.
  final double progress;

  String get episodeLabel =>
      AppLocalizations.tp('episode_number', {'num': '$episode'});
}
