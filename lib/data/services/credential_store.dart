import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/api_constants.dart';
import '../../feature/profile/data/models/user_profile.dart';

/// One restored session record: credentials plus the profile they belong to,
/// stored as a single value so a partial write can never mix sessions.
class StoredCredentials {
  const StoredCredentials({
    required this.account,
    required this.accessToken,
    required this.refreshToken,
    required this.profile,
  });

  final String account;
  final String accessToken;
  final String refreshToken;
  final UserProfile profile;
}

/// Secret session state in platform secure storage, tied to the API base URL
/// and account. Plaintext preferences keys from older builds are purged, and
/// records stored for another base URL are discarded so a new host never
/// receives an old bearer token.
class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage, String? baseUrl})
    : _storage = storage ?? const FlutterSecureStorage(),
      _baseUrl = baseUrl ?? ApiConstants.baseUrl;

  final FlutterSecureStorage _storage;
  final String _baseUrl;

  static const String _prefix = 'sg_secure_';
  static const List<String> legacyPrefKeys = [
    'sg_access_token',
    'sg_refresh_token',
    'sg_user_profile',
  ];

  String get _key => '$_prefix${Uri.encodeComponent(_baseUrl)}';

  /// Restores the record for the current base URL, or null when absent,
  /// malformed, tied to another base/account, or missing a credential.
  /// A profile alone never restores a session.
  Future<StoredCredentials?> read() async {
    try {
      await _purgeForeign();
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return null;
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) {
        await _storage.delete(key: _key);
        return null;
      }
      final account = json['account'] as String?;
      final access = json['accessToken'] as String?;
      final refresh = json['refreshToken'] as String?;
      final profileJson = json['profile'];
      if (account == null ||
          account.isEmpty ||
          access == null ||
          access.isEmpty ||
          profileJson is! Map<String, dynamic>) {
        await _storage.delete(key: _key);
        return null;
      }
      final profile = UserProfile.fromJson(profileJson);
      if (profile.identityNumber != account) {
        await _storage.delete(key: _key);
        return null;
      }
      return StoredCredentials(
        account: account,
        accessToken: access,
        refreshToken: refresh ?? '',
        profile: profile,
      );
    } catch (_) {
      return null;
    }
  }

  /// Replaces the record for the current base URL atomically; any older
  /// value for this base is overwritten in one write. Without an access
  /// token there is no session to restore, so nothing is stored.
  Future<void> write({
    required String account,
    required String? accessToken,
    required String? refreshToken,
    required UserProfile profile,
  }) async {
    if (accessToken == null || accessToken.isEmpty) return;
    try {
      await _purgeForeign();
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'account': account,
          'accessToken': accessToken,
          'refreshToken': refreshToken,
          'profile': profile.toJson(),
        }),
      );
    } catch (_) {}
  }

  /// Removes every credential this app could have written, for all base URLs
  /// and accounts, including legacy plaintext preferences.
  Future<void> clear() async {
    try {
      final all = await _storage.readAll();
      for (final key in all.keys.toList()) {
        if (key.startsWith('sg_')) {
          await _storage.delete(key: key);
        }
      }
    } catch (_) {}
    await _purgeLegacyPrefs();
  }

  /// Deletes records for other base URLs and any unscoped legacy secure keys.
  Future<void> _purgeForeign() async {
    try {
      final all = await _storage.readAll();
      for (final key in all.keys.toList()) {
        if (key.startsWith('sg_') && key != _key) {
          await _storage.delete(key: key);
        }
      }
    } catch (_) {}
    await _purgeLegacyPrefs();
  }

  Future<void> _purgeLegacyPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in legacyPrefKeys) {
        if (prefs.containsKey(key)) await prefs.remove(key);
      }
    } catch (_) {}
  }
}
