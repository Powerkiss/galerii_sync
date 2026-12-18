import 'package:flutter/foundation.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'secrets.dart';

class AuthService {
  static const FlutterAppAuth appAuth = FlutterAppAuth();

  static const FlutterSecureStorage storage = FlutterSecureStorage();

  static const String redirectUrl = 'galeriisync://oauth2redirect';

  static const String refreshTokenKey = 'dbx_refresh';
  static const String accessTokenKey = 'dbx_access';
  static const String expiryKey = 'dbx_expiry';

  static const AuthorizationServiceConfiguration dropboxConfig =
      AuthorizationServiceConfiguration(
        authorizationEndpoint: 'https://www.dropbox.com/oauth2/authorize',
        tokenEndpoint: 'https://api.dropboxapi.com/oauth2/token',
      );

  // Esmakordne Dropboxi autoriseerimine
  static Future<bool> loginDropbox() async {
    debugPrint('DROPBOX LOGIN START');

    try {
      final result = await appAuth.authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          Secrets.dropbox_APP_KEY,
          redirectUrl,
          serviceConfiguration: dropboxConfig,
          scopes: const [
            'files.metadata.read',
            'files.content.read',
            'files.content.write',
          ],
          additionalParameters: const {'token_access_type': 'offline'},
        ),
      );

      if (result.accessToken == null || result.refreshToken == null) {
        debugPrint('DROPBOX LOGIN FAILED: token puudub');
        return false;
      }

      await storage.write(key: accessTokenKey, value: result.accessToken);

      await storage.write(key: refreshTokenKey, value: result.refreshToken);

      final expiry = result.accessTokenExpirationDateTime;

      if (expiry != null) {
        await storage.write(key: expiryKey, value: expiry.toIso8601String());
      } else {
        await storage.delete(key: expiryKey);
      }

      debugPrint('DROPBOX LOGIN SUCCESS');
      debugPrint('DROPBOX REFRESH TOKEN SAVED');

      return true;
    } catch (e) {
      debugPrint('DROPBOX LOGIN ERROR: $e');
      return false;
    }
  }

  // Tagastab kehtiva access tokeni.
  // Vajadusel uuendab seda refresh tokeni abil.
  static Future<String?> getValidDropboxToken() async {
    final refreshToken = await storage.read(key: refreshTokenKey);

    if (refreshToken == null || refreshToken.isEmpty) {
      debugPrint('DROPBOX: esmane autoriseerimine puudub');
      return null;
    }

    final savedAccessToken = await storage.read(key: accessTokenKey);

    final savedExpiry = await storage.read(key: expiryKey);

    if (savedAccessToken != null && savedExpiry != null) {
      final expiry = DateTime.tryParse(savedExpiry);

      if (expiry != null &&
          DateTime.now().isBefore(
            expiry.subtract(const Duration(minutes: 5)),
          )) {
        return savedAccessToken;
      }
    }

    debugPrint('DROPBOX: refreshing access token');

    try {
      final result = await appAuth.token(
        TokenRequest(
          Secrets.dropbox_APP_KEY,
          redirectUrl,
          serviceConfiguration: dropboxConfig,
          refreshToken: refreshToken,
        ),
      );

      final newAccessToken = result.accessToken;

      if (newAccessToken == null) {
        debugPrint('DROPBOX TOKEN REFRESH FAILED');
        return null;
      }

      await storage.write(key: accessTokenKey, value: newAccessToken);

      if (result.refreshToken != null) {
        await storage.write(key: refreshTokenKey, value: result.refreshToken);
      }

      final expiry = result.accessTokenExpirationDateTime;

      if (expiry != null) {
        await storage.write(key: expiryKey, value: expiry.toIso8601String());
      } else {
        await storage.delete(key: expiryKey);
      }

      debugPrint('DROPBOX TOKEN REFRESH SUCCESS');

      return newAccessToken;
    } catch (e) {
      debugPrint('DROPBOX TOKEN REFRESH ERROR: $e');
      return null;
    }
  }

  // Kontrollib, kas Dropbox on juba autoriseeritud.
  static Future<bool> isDropboxConnected() async {
    final refreshToken = await storage.read(key: refreshTokenKey);

    return refreshToken != null && refreshToken.isNotEmpty;
  }
}
