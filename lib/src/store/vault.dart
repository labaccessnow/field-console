/// Secrets live in the OS keychain (Windows Credential Manager / macOS Keychain
/// / libsecret), keyed by connection id + field. Never on plaintext disk.
library;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CredentialVault {
  final FlutterSecureStorage _s;
  CredentialVault([FlutterSecureStorage? s])
      : _s = s ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  String _k(String id, String field) => 'fc:$id:$field';

  Future<void> setPassword(String id, String? v) => _set(id, 'password', v);
  Future<String?> password(String id) => _s.read(key: _k(id, 'password'));

  Future<void> setKeyPem(String id, String? v) => _set(id, 'keypem', v);
  Future<String?> keyPem(String id) => _s.read(key: _k(id, 'keypem'));

  Future<void> setPassphrase(String id, String? v) => _set(id, 'passphrase', v);
  Future<String?> passphrase(String id) => _s.read(key: _k(id, 'passphrase'));

  Future<void> _set(String id, String field, String? v) async {
    if (v == null || v.isEmpty) {
      await _s.delete(key: _k(id, field));
    } else {
      await _s.write(key: _k(id, field), value: v);
    }
  }

  Future<void> purge(String id) async {
    for (final f in ['password', 'keypem', 'passphrase']) {
      await _s.delete(key: _k(id, f));
    }
  }
}
