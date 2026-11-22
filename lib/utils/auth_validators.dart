import '../core/localization/app_localizations.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// AUTHENTICATION VALIDATORS (STRICT EMAIL & PASSWORD RULES)
/// ═══════════════════════════════════════════════════════════════════════════

const bool gmailOnly = true;
const int minPasswordLength = 6;
const int minUsernameLength = 3;

/// Set of known common domain typos for gmail.com
const Set<String> _gmailTypoDomains = {
  'gmal.com',
  'gmai.com',
  'gmial.com',
  'gamil.com',
  'gmail.con',
  'gmail.ru',
  'gmail.co',
  'gmail',
};

final RegExp _strictGmailRegex =
    RegExp(r'^[a-z0-9._%+-]+@gmail\.com$', caseSensitive: false);

final RegExp _generalEmailRegex = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    caseSensitive: false);

final RegExp _usernameAllowedCharsRegex =
    RegExp(r'^[a-zA-Zа-яА-ЯёЁәіңғүұқөһӘІҢҒҮҰҚӨҺ0-9 ]+$');

/// Validates email address with strict normalization and domain typo detection.
String? validateEmail(String? rawEmail) {
  if (rawEmail == null || rawEmail.trim().isEmpty) {
    return AppLocalizations.t('auth_error_email_empty');
  }

  // Inner spaces are strictly an error
  final String trimmed = rawEmail.trim();
  if (trimmed.contains(' ')) {
    return AppLocalizations.t('auth_error_email_invalid');
  }

  final String normalized = trimmed.toLowerCase();

  // Must contain an @ character and exactly one @
  final List<String> parts = normalized.split('@');
  if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
    return AppLocalizations.t('auth_error_email_invalid');
  }

  final String domain = parts[1];

  // Domain typo check (applies whether gmailOnly is true or false)
  if (_gmailTypoDomains.contains(domain)) {
    return AppLocalizations.t('auth_error_email_typo');
  }

  if (gmailOnly) {
    if (!_strictGmailRegex.hasMatch(normalized)) {
      return AppLocalizations.t('auth_error_email_invalid');
    }
  } else {
    if (!_generalEmailRegex.hasMatch(normalized)) {
      return AppLocalizations.t('auth_error_email_invalid');
    }
  }

  return null;
}

/// Validates password length without trimming.
String? validatePassword(String? password) {
  if (password == null || password.length < minPasswordLength) {
    return AppLocalizations.tp(
      'auth_error_password_length',
      {'min': '$minPasswordLength'},
    );
  }
  return null;
}

/// Validates username for Sign Up (letters, digits, spaces, min length).
String? validateUsername(String? rawUsername) {
  final String trimmed = rawUsername?.trim() ?? '';
  if (trimmed.length < minUsernameLength) {
    return AppLocalizations.tp(
      'auth_error_username_length',
      {'min': '$minUsernameLength'},
    );
  }

  if (!_usernameAllowedCharsRegex.hasMatch(trimmed)) {
    return AppLocalizations.t('auth_error_username_invalid');
  }

  return null;
}
