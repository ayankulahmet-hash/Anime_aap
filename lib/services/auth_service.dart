import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/localization/locale_provider.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/watch_history_state.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// AUTH SERVICE ARCHITECTURE (PERSISTENT SESSION ACROSS WEB & NATIVE)
/// ═══════════════════════════════════════════════════════════════════════════

/// Represents the active user profile in the application.
class AuthUser {
  const AuthUser({
    this.id = '',
    required this.username,
    required this.email,
    this.avatarUrl = '',
    this.language = 'kk',
    this.favoriteGenres = const <String>[],
    this.kodikEnabled = false,
    this.role = 'user',
    this.plan = 'free',
    this.planExpiresAt,
    this.planAutoRenew = false,
    this.aiDailyLimit = 5,
    this.aiRemainingToday = 5,
    this.aiUnlimited = false,
    this.isLoggedIn = true,
  });

  final String id;
  final String username;
  final String email;
  final String avatarUrl;
  final String language;
  final List<String> favoriteGenres;
  final bool kodikEnabled;
  final String role;
  final String plan;
  final String? planExpiresAt;
  final bool planAutoRenew;
  final int aiDailyLimit;
  final int aiRemainingToday;
  final bool aiUnlimited;
  final bool isLoggedIn;

  String get name => username;

  bool get isPaidPlan => plan == 'plus' || plan == 'pro';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': username,
        'username': username,
        'email': email,
        'avatarUrl': avatarUrl,
        'language': language,
        'favoriteGenres': favoriteGenres,
        'kodikEnabled': kodikEnabled,
        'role': role,
        'plan': plan,
        if (planExpiresAt != null) 'planExpiresAt': planExpiresAt,
        'planAutoRenew': planAutoRenew,
        'aiDailyLimit': aiDailyLimit,
        'aiRemainingToday': aiRemainingToday,
        'aiUnlimited': aiUnlimited,
        'isLoggedIn': isLoggedIn,
      };

  static List<String> _parseGenres(dynamic raw) {
    if (raw == null) return const <String>[];
    if (raw is List) {
      return raw
          .map((e) => (e ?? '').toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return const <String>[];
      if (trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is List) {
            return decoded
                .map((e) => (e ?? '').toString().trim())
                .where((s) => s.isNotEmpty)
                .toList();
          }
        } catch (_) {}
      }
      return trimmed
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return const <String>[];
  }

  static bool _parseBool(dynamic raw, {bool fallback = false}) {
    if (raw == null) return fallback;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is String) {
      final v = raw.trim().toLowerCase();
      if (v == 'true' || v == '1' || v == 'yes') return true;
      if (v == 'false' || v == '0' || v == 'no') return false;
    }
    return fallback;
  }

  factory AuthUser.fromJson(Map<String, dynamic> rawJson) {
    final Map<String, dynamic> json = rawJson['user'] is Map
        ? Map<String, dynamic>.from(rawJson['user'] as Map)
        : rawJson;

    final String email = (json['email'] ?? '').toString().trim().toLowerCase();
    final String rawName =
        (json['name'] ?? json['username'] ?? '').toString().trim();
    final String cleanName = rawName.isNotEmpty && !rawName.contains('@')
        ? rawName
        : (email.contains('@') ? email.split('@').first : rawName);
    final String avatar =
        (json['avatarUrl'] ?? json['avatar_url'] ?? '').toString().trim();
    final String lang =
        (json['language'] ?? localeNotifier.currentLanguage).toString().trim();
    final List<String> genres =
        _parseGenres(json['favoriteGenres'] ?? json['favorite_genres']);
    final bool kodik = _parseBool(
      json['kodikEnabled'] ?? json['kodik_enabled'],
      fallback: false,
    );
    final String role = (json['role'] ?? 'user').toString().trim();
    final String rawPlan =
        (json['plan'] ?? 'free').toString().trim().toLowerCase();
    final String plan =
        (rawPlan == 'plus' || rawPlan == 'pro') ? rawPlan : 'free';
    final String? planExpiresAt =
        (json['planExpiresAt'] ?? json['plan_expires_at'])?.toString().trim();
    final bool planAutoRenew = _parseBool(
      json['planAutoRenew'] ?? json['plan_auto_renew'],
      fallback: false,
    );
    final int defaultLimit = plan == 'pro' ? 100 : (plan == 'plus' ? 30 : 5);
    final int aiDailyLimit = (json['aiDailyLimit'] is num)
        ? (json['aiDailyLimit'] as num).toInt()
        : defaultLimit;
    final int aiRemainingToday = (json['aiRemainingToday'] is num)
        ? (json['aiRemainingToday'] as num).toInt()
        : aiDailyLimit;
    final bool aiUnlimited = _parseBool(
      json['aiUnlimited'] ?? json['ai_unlimited'],
      fallback: false,
    );

    return AuthUser(
      id: (json['id'] ?? '').toString().trim(),
      username: cleanName,
      email: email,
      avatarUrl: avatar,
      language: lang.isNotEmpty ? lang : 'kk',
      favoriteGenres: List<String>.unmodifiable(genres),
      kodikEnabled: kodik,
      role: role.isNotEmpty ? role : 'user',
      plan: plan,
      planExpiresAt:
          (planExpiresAt != null && planExpiresAt.isNotEmpty) ? planExpiresAt : null,
      planAutoRenew: planAutoRenew,
      aiDailyLimit: aiDailyLimit,
      aiRemainingToday: aiRemainingToday,
      aiUnlimited: aiUnlimited,
      isLoggedIn: _parseBool(json['isLoggedIn'], fallback: true),
    );
  }

  AuthUser copyWith({
    String? id,
    String? username,
    String? email,
    String? avatarUrl,
    String? language,
    List<String>? favoriteGenres,
    bool? kodikEnabled,
    String? role,
    String? plan,
    String? planExpiresAt,
    bool? planAutoRenew,
    int? aiDailyLimit,
    int? aiRemainingToday,
    bool? aiUnlimited,
    bool? isLoggedIn,
  }) {
    return AuthUser(
      id: id ?? this.id,
      username: username ?? this.username,
      email: email ?? this.email,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      language: language ?? this.language,
      favoriteGenres: favoriteGenres ?? this.favoriteGenres,
      kodikEnabled: kodikEnabled ?? this.kodikEnabled,
      role: role ?? this.role,
      plan: plan ?? this.plan,
      planExpiresAt: planExpiresAt ?? this.planExpiresAt,
      planAutoRenew: planAutoRenew ?? this.planAutoRenew,
      aiDailyLimit: aiDailyLimit ?? this.aiDailyLimit,
      aiRemainingToday: aiRemainingToday ?? this.aiRemainingToday,
      aiUnlimited: aiUnlimited ?? this.aiUnlimited,
      isLoggedIn: isLoggedIn ?? this.isLoggedIn,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthUser &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          username == other.username &&
          email == other.email &&
          avatarUrl == other.avatarUrl &&
          language == other.language &&
          kodikEnabled == other.kodikEnabled &&
          role == other.role &&
          isLoggedIn == other.isLoggedIn &&
          listEquals(favoriteGenres, other.favoriteGenres);

  @override
  int get hashCode => Object.hash(
        id,
        username,
        email,
        avatarUrl,
        language,
        Object.hashAll(favoriteGenres),
        kodikEnabled,
        role,
        isLoggedIn,
      );
}

/// Domain exception for authentication errors.
/// Never contains passwords, emails, or system traces.
class AuthException implements Exception {
  const AuthException(this.code);

  final String code;

  static const String alreadyRegistered = 'already_registered';
  static const String differentAccountExists = 'different_account_exists';
  static const String noAccount = 'no_account';
  static const String wrongCredentials = 'wrong_credentials';

  @override
  String toString() => 'AuthException($code)';
}

/// Abstract contract for authentication.
abstract class AuthService {
  static AuthService get instance => authService;

  /// Reactive state for current authenticated user profile.
  ValueListenable<AuthUser?> get currentUser;

  /// Synchronous check whether an authenticated user session is currently active.
  bool get isLoggedIn;

  /// Reactive avatar URL (works for both signed-in and guest profiles).
  ValueListenable<String> get avatarUrlNotifier;

  /// Initializes cached session state on app boot (must be awaited before runApp).
  Future<void> init();

  /// Whether a local account is currently registered on this device.
  Future<bool> hasAccount();

  /// Returns the registered account email if one exists.
  Future<String?> getSavedAccountEmail();

  /// Registers a new account. If a different account exists on device and [forceOverwrite]
  /// is false, throws [AuthException.differentAccountExists].
  Future<void> register(
    String username,
    String email,
    String password, {
    bool forceOverwrite = false,
  });

  /// Signs into existing account. Throws [AuthException.noAccount] if no account exists
  /// or [AuthException.wrongCredentials] on email/password mismatch.
  Future<void> login(String email, String password);

  /// Updates/creates the active persistent session from Email, Register, or Google login screens.
  Future<void> signInWithSession({
    required String username,
    required String email,
    String? avatarUrl,
    String? id,
    String? language,
    List<String>? favoriteGenres,
    bool? kodikEnabled,
    String? role,
    Map<String, dynamic>? serverUser,
  });

  /// Updates the user's avatar URL/path and syncs to SharedPreferences & backend.
  Future<void> updateAvatar(String avatarUrl);

  /// Syncs the selected UI language (`kk` / `ru` / `en`) to the server profile when signed in.
  Future<void> syncLanguagePreference(String langCode);

  /// Updates active user plan & AI quota fields from a verified server response.
  Future<void> applyServerUserProfile(Map<String, dynamic> serverUser);

  /// Signs out of current account and clears `saved_user_session`.
  Future<void> logout();

  /// Permanently removes the local account profile, secure hash, and salt.
  Future<void> deleteProfile();
}

class LocalAuthService implements AuthService {
  LocalAuthService({
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  /// Primary persistent session keys (stored in browser localStorage on Web, file on Native).
  static const String savedUserSessionKey = 'saved_user_session';
  static const String savedAuthTokenKey = 'saved_auth_token';
  static const String isLoggedInKey = 'is_logged_in';

  /// Legacy compatibility keys.
  static const String _kUsernameKey = 'demo_auth_username';
  static const String _kEmailKey = 'demo_auth_email';
  static const String _kAvatarUrlKey = 'demo_auth_avatar_url';
  static const String _kIsLoggedInKey = 'demo_auth_is_logged_in';

  static const String _kPasswordSaltKey = 'demo_auth_salt';
  static const String _kPasswordHashKey = 'demo_auth_password_hash';

  final FlutterSecureStorage _secureStorage;
  final ValueNotifier<AuthUser?> _currentUserNotifier =
      ValueNotifier<AuthUser?>(null);
  final ValueNotifier<String> _avatarUrlNotifier = ValueNotifier<String>('');

  @override
  ValueListenable<AuthUser?> get currentUser => _currentUserNotifier;

  @override
  bool get isLoggedIn => _currentUserNotifier.value?.isLoggedIn == true;

  @override
  ValueListenable<String> get avatarUrlNotifier => _avatarUrlNotifier;

  Future<void> _persistSession(SharedPreferences prefs, AuthUser user) async {
    final String prevEmail = ApiService.activeUserEmail.trim().toLowerCase();
    final String nextEmail = user.email.trim().toLowerCase();
    final bool accountSwitched = prevEmail != nextEmail;

    if (accountSwitched) {
      // Жаңа аккаунт кіргенде ескі аккаунттың дерегі араласып кетпес үшін жадты лезде тазалаймыз
      BookmarkManager.clearMemoryOnly();
      watchHistoryState.clearMemoryOnly();
    }

    await prefs.setString(savedUserSessionKey, jsonEncode(user.toJson()));
    await prefs.setBool(isLoggedInKey, true);
    if (ApiService.authToken.isNotEmpty) {
      await prefs.setString(savedAuthTokenKey, ApiService.authToken);
    }
    await prefs.setString(_kUsernameKey, user.username);
    await prefs.setString(_kEmailKey, user.email);
    if (user.avatarUrl.isNotEmpty) {
      await prefs.setString(_kAvatarUrlKey, user.avatarUrl);
    }
    await prefs.setBool(_kIsLoggedInKey, true);

    ApiService.setSessionIdentity(email: user.email, id: user.id);
    ApiService.setUserEmail(user.email);
    _avatarUrlNotifier.value = user.avatarUrl;
    _currentUserNotifier.value = user;

    if (accountSwitched && nextEmail.isNotEmpty) {
      unawaited(BookmarkManager.loadBookmarks());
      unawaited(watchHistoryState.loadHistory());
    }
  }

  @override
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? rawSession = prefs.getString(savedUserSessionKey);
      final bool persistedLoggedIn = prefs.getBool(isLoggedInKey) ??
          prefs.getBool(_kIsLoggedInKey) ??
          false;

      AuthUser? restoredUser;

      // 1. Primary: restore complete JSON profile from `saved_user_session`
      if (rawSession != null && rawSession.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawSession);
          if (decoded is Map<String, dynamic>) {
            final parsed = AuthUser.fromJson(decoded);
            if (parsed.email.isNotEmpty) {
              restoredUser = parsed.copyWith(isLoggedIn: true);
            }
          }
        } catch (_) {}
      }

      // 2. Fallback: migrate legacy demo_auth_* keys seamlessly if present
      if (restoredUser == null && persistedLoggedIn) {
        final String? email = prefs.getString(_kEmailKey);
        final String? username = prefs.getString(_kUsernameKey);
        final String avatarUrl = (prefs.getString(_kAvatarUrlKey) ?? '').trim();
        if (email != null &&
            email.trim().isNotEmpty &&
            username != null &&
            username.trim().isNotEmpty) {
          restoredUser = AuthUser(
            username: username.trim(),
            email: email.trim().toLowerCase(),
            avatarUrl: avatarUrl,
            language: localeNotifier.currentLanguage,
            isLoggedIn: true,
          );
          await _persistSession(prefs, restoredUser);
        }
      }

      if (restoredUser != null &&
          (persistedLoggedIn || rawSession != null)) {
        final String savedToken =
            (prefs.getString(savedAuthTokenKey) ?? '').trim();
        ApiService.setAuthToken(savedToken);
        ApiService.setSessionIdentity(
          email: restoredUser.email,
          id: restoredUser.id,
          token: savedToken,
        );
        ApiService.setUserEmail(restoredUser.email);
        _avatarUrlNotifier.value = restoredUser.avatarUrl;
        _currentUserNotifier.value = restoredUser;

        // Фондық режимде тек нақты HTTP 403 (isBanned == true) болса ғана шығарады;
        // желі қатесі / 404 / 500 кезінде сессияны ЕШҚАШАН өшірмейді!
        unawaited(_verifyBanStatusOnBoot(restoredUser.email));
      } else {
        final String savedAvatar =
            (prefs.getString(_kAvatarUrlKey) ?? '').trim();
        _avatarUrlNotifier.value = savedAvatar;
        ApiService.setSessionIdentity(email: null, id: null, token: '');
        ApiService.setAuthToken(null);
        ApiService.setUserEmail(null);
        _currentUserNotifier.value = null;
      }
    } catch (_) {
      // Never crash app boot on storage read issue
    }
  }

  Future<void> _verifyBanStatusOnBoot(String email) async {
    try {
      final res = await ApiService.checkAuthStatus(email: email);
      // Тек сервер нақты HTTP 403 және isBanned == true қайтарғанда ғана шығарамыз
      if (res.statusCode == 403 && res.isBanned) {
        await logout();
        return;
      }
      // Егер серверден жаңартылған профиль келсе, локалды сессияны үнсіз жаңартамыз
      final existing = _currentUserNotifier.value;
      final serverUser = res.user;
      if (existing != null &&
          res.success &&
          !res.offline &&
          serverUser != null) {
        final parsed = AuthUser.fromJson(serverUser);
        if (parsed.email == existing.email) {
          final merged = existing.copyWith(
            id: parsed.id.isNotEmpty ? parsed.id : existing.id,
            username:
                parsed.username.isNotEmpty ? parsed.username : existing.username,
            avatarUrl: parsed.avatarUrl.isNotEmpty
                ? parsed.avatarUrl
                : existing.avatarUrl,
            language:
                parsed.language.isNotEmpty ? parsed.language : existing.language,
            favoriteGenres: parsed.favoriteGenres.isNotEmpty
                ? parsed.favoriteGenres
                : existing.favoriteGenres,
            kodikEnabled: parsed.kodikEnabled || existing.kodikEnabled,
            role: parsed.role.isNotEmpty ? parsed.role : existing.role,
          );
          if (merged != existing) {
            final prefs = await SharedPreferences.getInstance();
            await _persistSession(prefs, merged);
          }
        }
      }
    } catch (_) {
      // Желі/сервер қатесінде локалды сессия сақталады
    }
  }

  @override
  Future<bool> hasAccount() async {
    final prefs = await SharedPreferences.getInstance();
    final String? session = prefs.getString(savedUserSessionKey);
    if (session != null && session.trim().isNotEmpty) return true;
    final String? email = prefs.getString(_kEmailKey);
    return email != null && email.isNotEmpty;
  }

  @override
  Future<String?> getSavedAccountEmail() async {
    final active = _currentUserNotifier.value?.email;
    if (active != null && active.isNotEmpty) return active;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kEmailKey);
  }

  @override
  Future<void> register(
    String username,
    String email,
    String password, {
    bool forceOverwrite = false,
  }) async {
    final String normalizedEmail = email.trim().toLowerCase();
    final String trimmedUsername = username.trim();

    final prefs = await SharedPreferences.getInstance();
    final String? existingEmail = prefs.getString(_kEmailKey);

    if (existingEmail != null && existingEmail.isNotEmpty) {
      if (existingEmail == normalizedEmail) {
        throw const AuthException(AuthException.alreadyRegistered);
      } else if (!forceOverwrite) {
        throw const AuthException(AuthException.differentAccountExists);
      }
    }

    // Generate random cryptographic salt and compute SHA-256 hash
    final String salt = _generateSecureSalt();
    final String hash = _computeSaltedHash(salt, password);

    // Write salt and salted hash to secure storage ONLY (never plain text)
    try {
      await _secureStorage.write(key: _kPasswordSaltKey, value: salt);
      await _secureStorage.write(key: _kPasswordHashKey, value: hash);
    } catch (_) {}

    final String savedAvatar = (prefs.getString(_kAvatarUrlKey) ?? '').trim();
    final user = AuthUser(
      username: trimmedUsername,
      email: normalizedEmail,
      avatarUrl: savedAvatar,
      language: localeNotifier.currentLanguage,
      isLoggedIn: true,
    );
    await _persistSession(prefs, user);
  }

  @override
  Future<void> login(String email, String password) async {
    final String normalizedEmail = email.trim().toLowerCase();

    // Artificial delay to simulate network request, show button loading, and prevent double-taps
    await Future<void>.delayed(const Duration(milliseconds: 320));

    final prefs = await SharedPreferences.getInstance();
    final String? savedEmail = prefs.getString(_kEmailKey);
    final String? savedUsername = prefs.getString(_kUsernameKey);

    if (savedEmail == null || savedEmail.isEmpty || savedUsername == null) {
      throw const AuthException(AuthException.noAccount);
    }

    // Retrieve salt and hash from secure storage
    final String? salt = await _secureStorage.read(key: _kPasswordSaltKey);
    final String? storedHash =
        await _secureStorage.read(key: _kPasswordHashKey);

    if (salt == null || storedHash == null) {
      throw const AuthException(AuthException.wrongCredentials);
    }

    final String computedHash = _computeSaltedHash(salt, password);

    // Verify email and salted hash with constant-time check to prevent timing attacks
    final bool emailMatches = savedEmail == normalizedEmail;
    final bool hashMatches = _secureEquals(storedHash, computedHash);

    if (!emailMatches || !hashMatches) {
      throw const AuthException(AuthException.wrongCredentials);
    }

    final String savedAvatar = (prefs.getString(_kAvatarUrlKey) ?? '').trim();
    final user = AuthUser(
      username: savedUsername,
      email: savedEmail,
      avatarUrl: savedAvatar,
      language: localeNotifier.currentLanguage,
      isLoggedIn: true,
    );
    await _persistSession(prefs, user);
  }

  @override
  Future<void> signInWithSession({
    required String username,
    required String email,
    String? avatarUrl,
    String? id,
    String? language,
    List<String>? favoriteGenres,
    bool? kodikEnabled,
    String? role,
    Map<String, dynamic>? serverUser,
  }) async {
    final String normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return;

    final AuthUser? parsedServer =
        serverUser != null ? AuthUser.fromJson(serverUser) : null;

    final String cleanUsername = username.trim().isNotEmpty
        ? username.trim()
        : (parsedServer != null && parsedServer.username.isNotEmpty
            ? parsedServer.username
            : normalizedEmail.split('@').first);

    final prefs = await SharedPreferences.getInstance();
    final String resolvedAvatar = (avatarUrl ?? '').trim().isNotEmpty
        ? avatarUrl!.trim()
        : (parsedServer != null && parsedServer.avatarUrl.isNotEmpty
            ? parsedServer.avatarUrl
            : (prefs.getString(_kAvatarUrlKey) ?? '').trim());

    final user = AuthUser(
      id: (id ?? '').trim().isNotEmpty
          ? id!.trim()
          : (parsedServer?.id ?? _currentUserNotifier.value?.id ?? ''),
      username: cleanUsername,
      email: normalizedEmail,
      avatarUrl: resolvedAvatar,
      language: (language ?? '').trim().isNotEmpty
          ? language!.trim()
          : (parsedServer?.language ?? localeNotifier.currentLanguage),
      favoriteGenres: favoriteGenres ??
          (parsedServer != null && parsedServer.favoriteGenres.isNotEmpty
              ? parsedServer.favoriteGenres
              : (_currentUserNotifier.value?.favoriteGenres ?? const <String>[])),
      kodikEnabled: kodikEnabled ??
          parsedServer?.kodikEnabled ??
          _currentUserNotifier.value?.kodikEnabled ??
          false,
      role: (role ?? '').trim().isNotEmpty
          ? role!.trim()
          : (parsedServer?.role ?? _currentUserNotifier.value?.role ?? 'user'),
      isLoggedIn: true,
    );

    await _persistSession(prefs, user);
  }

  @override
  Future<void> updateAvatar(String avatarUrl) async {
    final String cleanAvatar = avatarUrl.trim();
    final prefs = await SharedPreferences.getInstance();
    if (cleanAvatar.isEmpty) {
      await prefs.remove(_kAvatarUrlKey);
    } else {
      await prefs.setString(_kAvatarUrlKey, cleanAvatar);
    }
    _avatarUrlNotifier.value = cleanAvatar;

    final AuthUser? existing = _currentUserNotifier.value;
    if (existing != null) {
      final updated = existing.copyWith(avatarUrl: cleanAvatar);
      await _persistSession(prefs, updated);
      unawaited(
        ApiService.updateUserProfile(
          name: updated.username,
          email: updated.email,
          avatarUrl: cleanAvatar,
        ),
      );
    }
  }

  @override
  Future<void> syncLanguagePreference(String langCode) async {
    final AuthUser? existing = _currentUserNotifier.value;
    if (existing == null || !existing.isLoggedIn) return;
    final prefs = await SharedPreferences.getInstance();
    final updated = existing.copyWith(language: langCode);
    await _persistSession(prefs, updated);
    unawaited(
      ApiService.updateUserProfile(
        name: updated.username,
        email: updated.email,
        avatarUrl: updated.avatarUrl,
        language: langCode,
      ),
    );
  }

  @override
  Future<void> applyServerUserProfile(Map<String, dynamic> serverUser) async {
    final existing = _currentUserNotifier.value;
    if (existing == null) return;
    final parsed = AuthUser.fromJson(serverUser);
    final updated = existing.copyWith(
      id: parsed.id.isNotEmpty ? parsed.id : existing.id,
      username: parsed.username.isNotEmpty ? parsed.username : existing.username,
      avatarUrl: parsed.avatarUrl.isNotEmpty ? parsed.avatarUrl : existing.avatarUrl,
      role: parsed.role.isNotEmpty ? parsed.role : existing.role,
      plan: parsed.plan,
      planExpiresAt: parsed.planExpiresAt,
      planAutoRenew: parsed.planAutoRenew,
      aiDailyLimit: parsed.aiDailyLimit,
      aiRemainingToday: parsed.aiRemainingToday,
      aiUnlimited: parsed.aiUnlimited,
    );
    final prefs = await SharedPreferences.getInstance();
    await _persistSession(prefs, updated);
  }

  @override
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(savedUserSessionKey);
    await prefs.remove(savedAuthTokenKey);
    await prefs.setBool(isLoggedInKey, false);
    await prefs.setBool(_kIsLoggedInKey, false);
    ApiService.setSessionIdentity(email: null, id: null, token: '');
    ApiService.setAuthToken(null);
    ApiService.setUserEmail(null);
    BookmarkManager.clearMemoryOnly();
    watchHistoryState.clearMemoryOnly();
    _avatarUrlNotifier.value = '';
    _currentUserNotifier.value = null;
  }

  @override
  Future<void> deleteProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(savedUserSessionKey);
    await prefs.remove(savedAuthTokenKey);
    await prefs.remove(isLoggedInKey);
    await prefs.remove(_kUsernameKey);
    await prefs.remove(_kEmailKey);
    await prefs.remove(_kAvatarUrlKey);
    await prefs.remove(_kIsLoggedInKey);

    try {
      await _secureStorage.delete(key: _kPasswordSaltKey);
      await _secureStorage.delete(key: _kPasswordHashKey);
    } catch (_) {}

    ApiService.setSessionIdentity(email: null, id: null);
    ApiService.setUserEmail(null);
    BookmarkManager.clearMemoryOnly();
    watchHistoryState.clearMemoryOnly();
    _avatarUrlNotifier.value = '';
    _currentUserNotifier.value = null;
  }

  String _generateSecureSalt() {
    final Random random = Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  String _computeSaltedHash(String salt, String password) {
    final String combined = '$salt:$password';
    return sha256.convert(utf8.encode(combined)).toString();
  }

  bool _secureEquals(String a, String b) {
    if (a.length != b.length) return false;
    int result = 0;
    for (int i = 0; i < a.length; i++) {
      result |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return result == 0;
  }
}

/// Global shared authentication service instance.
final AuthService authService = LocalAuthService();
