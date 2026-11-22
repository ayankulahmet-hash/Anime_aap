import 'anime.dart';

/// Ескі статикалық mock деректер толығымен өшірілді.
/// Барлық деректер тек `AnimeRepository` (Jikan API v4) арқылы динамикалық жүктеледі.
abstract final class MockData {
  static const List<String> onboardingPosters = [];
  static const List<AnimeModel> animes = [];
  static const List<ContinueWatchingItem> continueWatching = [];
  static const List<AnimeModel> popular = [];
}
