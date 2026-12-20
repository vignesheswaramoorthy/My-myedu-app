// Secure on-device storage for the MyEdu session.
// flutter_secure_storage keeps values in the Android Keystore-backed
// EncryptedSharedPreferences. Nothing here ever leaves the device.
//
// PERSISTENT LOGIN: the token stays stored until the user logs out — closing
// the app never logs him out. On launch the app validates the saved token
// first; only if it is expired AND the silent re-login fails does the login
// screen appear again.
//
// The API has NO refresh-token endpoint. Like the official app, the silent
// re-login uses the email + password stored here (on-device only, never
// logged, sent only to https://api3.myedu.oshsu.kg/ when a 401 says the
// token expired). Both are deleted on logout.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStore {
  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'myedu_token';
  static const _emailKey = 'myedu_email';
  static const _passKey = 'myedu_password';

  static Future<void> saveSession(
    String token,
    String email,
    String password,
  ) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _emailKey, value: email);
    await _storage.write(key: _passKey, value: password);
  }

  static Future<void> saveToken(String token) async {
    await _storage.write(key: _tokenKey, value: token);
  }

  static Future<String?> readToken() => _storage.read(key: _tokenKey);

  static Future<String?> readEmail() => _storage.read(key: _emailKey);

  static Future<String?> readPassword() => _storage.read(key: _passKey);

  /// Kept for the Profile tab ("Logged in as:").
  static Future<String?> readUsername() => readEmail();

  static Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _emailKey);
    await _storage.delete(key: _passKey);
  }
}
