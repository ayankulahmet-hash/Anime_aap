import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/localization/locale_provider.dart';
import '../data/api_service.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// AUTH SERVICE ARCHITECTURE (SMALL AND REPLACEABLE)
/// ═══════════════════════════════════════════════════════════════════════════

/// Represents the active user profile in the application.
class AuthUser {
  const AuthUser({
    required this.username,
    required this.email,
    this.avatarUrl = '',
    this.isLoggedIn = true,
  });

  final String username;
  final String email;
  final String avatarUrl;
  final bool isLoggedIn;

  AuthUser copyWith({
    String? username,
    String? email,
    String? avatarUrl,
    bool? isLoggedIn,
  }) {
    return AuthUser(
      username: username ?? this.username,
      email: email ?? this.email,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isLoggedIn: isLoggedIn ?? this.isLoggedIn,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthUser &&
          runtimeType == other.runtimeType &&
          username == other.username &&
          email == other.email &&
          avatarUrl == other.avatarUrl &&
          isLoggedIn == other.isLoggedIn;

  @override
  int get hashCode =>
      username.hashCode ^
      email.hashCode ^
      avatarUrl.hashCode ^
      isLoggedIn.hashCode;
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
/// Can be cleanly substituted with Firebase Auth, Supabase, or REST API without touching UI.
abstract class AuthService {
  /// Reactive state for current authenticated user profile.
  ValueListenable<AuthUser?> get currentUser;

  /// Reactive avatar URL (works for both signed-in and guest profiles).
  ValueListenable<String> get avatarUrlNotifier;

  /// Initializes cached session state on app boot.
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

  /// Updates/creates the active session from onboarding or external login screens.
  Future<void> signInWithSession({
    required String username,
    required String email,
    String? avatarUrl,
  });

  /// Updates the user's avatar URL/path and syncs to SharedPreferences & backend.
  Future<void> updateAvatar(String avatarUrl);

  /// Signs out of current account while keeping the account and hash on device.
  Future<void> logout();

  /// Permanently removes the local account profile, secure hash, and salt.
  Future<void> deleteProfile();
}

// ─────────────────────────────────────────────────────────────────────────────
// NOTE: This is a demo-grade local profile system for offline/demo use only.
// It is NOT a production-ready authentication or real account system.
// Password is NEVER stored in plain-text and NEVER logged.
// ─────────────────────────────────────────────────────────────────────────────
class LocalAuthService implements AuthService {
  LocalAuthService({
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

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
  ValueListenable<String> get avatarUrlNotifier => _avatarUrlNotifier;

  @override
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? email = prefs.getString(_kEmailKey);
      final String? username = prefs.getString(_kUsernameKey);
      final String avatarUrl = (prefs.getString(_kAvatarUrlKey) ?? '').trim();
      final bool isLoggedIn = prefs.getBool(_kIsLoggedInKey) ?? false;

      _avatarUrlNotifier.value = avatarUrl;

      if (email != null &&
          email.isNotEmpty &&
          username != null &&
          username.isNotEmpty &&
          isLoggedIn) {
        ApiService.setSessionIdentity(email: email);
        _currentUserNotifier.value = AuthUser(
          username: username,
          email: email,
          avatarUrl: avatarUrl,
          isLoggedIn: true,
        );
        // Фондық режимде серверден Ban (бұғатталу) күйін тексеру
        unawaited(_verifyBanStatusOnBoot(email));
      } else {
        ApiService.setSessionIdentity(email: null, id: null);
        _currentUserNotifier.value = null;
      }
    } catch (_) {
      _currentUserNotifier.value = null;
    }
  }

  Future<void> _verifyBanStatusOnBoot(String email) async {
    final res = await ApiService.checkAuthStatus(email: email);
    if (res.isBanned) {
      await logout();
    }
  }

  @override
  Future<bool> hasAccount() async {
    final prefs = await SharedPreferences.getInstance();
    final String? email = prefs.getString(_kEmailKey);
    return email != null && email.isNotEmpty;
  }

  @override
  Future<String?> getSavedAccountEmail() async {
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
    await _secureStorage.write(key: _kPasswordSaltKey, value: salt);
    await _secureStorage.write(key: _kPasswordHashKey, value: hash);

    // Save profile metadata to SharedPreferences
    await prefs.setString(_kUsernameKey, trimmedUsername);
    await prefs.setString(_kEmailKey, normalizedEmail);
    await prefs.setBool(_kIsLoggedInKey, true);
    final String savedAvatar = (prefs.getString(_kAvatarUrlKey) ?? '').trim();

    _currentUserNotifier.value = AuthUser(
      username: trimmedUsername,
      email: normalizedEmail,
      avatarUrl: savedAvatar,
      isLoggedIn: true,
    );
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
      // ONE generic message; do not reveal whether email or password was wrong
      throw const AuthException(AuthException.wrongCredentials);
    }

    final String savedAvatar = (prefs.getString(_kAvatarUrlKey) ?? '').trim();
    _avatarUrlNotifier.value = savedAvatar;

    await prefs.setBool(_kIsLoggedInKey, true);
    ApiService.setSessionIdentity(email: savedEmail);
    _currentUserNotifier.value = AuthUser(
      username: savedUsername,
      email: savedEmail,
      avatarUrl: savedAvatar,
      isLoggedIn: true,
    );
  }

  @override
  Future<void> signInWithSession({
    required String username,
    required String email,
    String? avatarUrl,
  }) async {
    final String normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return;

    final String cleanUsername = username.trim().isNotEmpty
        ? username.trim()
        : normalizedEmail.split('@').first;

    final prefs = await SharedPreferences.getInstance();
    final String resolvedAvatar = (avatarUrl ?? '').trim().isNotEmpty
        ? avatarUrl!.trim()
        : (prefs.getString(_kAvatarUrlKey) ?? '').trim();

    await prefs.setString(_kUsernameKey, cleanUsername);
    await prefs.setString(_kEmailKey, normalizedEmail);
    if (resolvedAvatar.isNotEmpty) {
      await prefs.setString(_kAvatarUrlKey, resolvedAvatar);
    }
    await prefs.setBool(_kIsLoggedInKey, true);

    ApiService.setSessionIdentity(email: normalizedEmail);
    _avatarUrlNotifier.value = resolvedAvatar;
    _currentUserNotifier.value = AuthUser(
      username: cleanUsername,
      email: normalizedEmail,
      avatarUrl: resolvedAvatar,
      isLoggedIn: true,
    );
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
      _currentUserNotifier.value = existing.copyWith(avatarUrl: cleanAvatar);
      unawaited(
        ApiService.registerUser(
          name: existing.username,
          email: existing.email,
          avatarUrl: cleanAvatar,
        ),
      );
    }
  }

  @override
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kIsLoggedInKey, false);
    ApiService.setSessionIdentity(email: null, id: null);
    _currentUserNotifier.value = null;
  }

  @override
  Future<void> deleteProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUsernameKey);
    await prefs.remove(_kEmailKey);
    await prefs.remove(_kAvatarUrlKey);
    await prefs.remove(_kIsLoggedInKey);

    await _secureStorage.delete(key: _kPasswordSaltKey);
    await _secureStorage.delete(key: _kPasswordHashKey);

    ApiService.setSessionIdentity(email: null, id: null);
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
