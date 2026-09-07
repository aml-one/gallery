import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class VaultService {
  VaultService._();

  static const _pinKey = 'vault_pin_hash';
  static const _secretKey = 'vault_secret';
  static const _storage = FlutterSecureStorage();
  static final _auth = LocalAuthentication();
  static final _aes = AesGcm.with256bits();

  static bool unlocked = false;

  static Future<bool> get hasPin async =>
      (await _storage.read(key: _pinKey)) != null;

  static Future<void> setPin(String pin) async {
    await _storage.write(key: _pinKey, value: _hash(pin));
    unlocked = true;
  }

  static Future<bool> unlockWithPin(String pin) async {
    final stored = await _storage.read(key: _pinKey);
    if (stored == null) return false;
    unlocked = stored == _hash(pin);
    return unlocked;
  }

  static Future<bool> unlockWithBiometrics() async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'Unlock Gallery vault',
        options: const AuthenticationOptions(biometricOnly: true),
      );
      unlocked = ok;
      return ok;
    } catch (_) {
      return false;
    }
  }

  static void lock() => unlocked = false;

  static Future<Directory> _dir() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory(p.join(root.path, 'vault'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static Future<List<File>> list() async {
    if (!unlocked) return const [];
    final dir = await _dir();
    return dir
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.gvault'))
        .toList()
      ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
  }

  static Future<File> importFile(File source) async {
    if (!unlocked) throw StateError('Vault is locked');
    final bytes = await source.readAsBytes();
    final sealed = await _seal(bytes);
    final dir = await _dir();
    final dest = File(
      p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}.gvault'),
    );
    await dest.writeAsBytes(sealed, flush: true);
    return dest;
  }

  static Future<Uint8List> reveal(File vaultFile) async {
    if (!unlocked) throw StateError('Vault is locked');
    return _open(await vaultFile.readAsBytes());
  }

  static Future<void> delete(File vaultFile) async {
    if (vaultFile.existsSync()) await vaultFile.delete();
  }

  static String _hash(String pin) {
    return sha256.convert(utf8.encode('aml-gallery-pin-v1:$pin')).toString();
  }

  static Future<SecretKey> _key() async {
    var raw = await _storage.read(key: _secretKey);
    if (raw == null) {
      final key = await _aes.newSecretKey();
      final bytes = await key.extractBytes();
      raw = base64Encode(bytes);
      await _storage.write(key: _secretKey, value: raw);
      return SecretKey(bytes);
    }
    return SecretKey(base64Decode(raw));
  }

  static Future<Uint8List> _seal(Uint8List plain) async {
    final key = await _key();
    final box = await _aes.encrypt(plain, secretKey: key);
    final nonce = Uint8List.fromList(box.nonce);
    final cipher = Uint8List.fromList(box.cipherText);
    final mac = Uint8List.fromList(box.mac.bytes);
    final out = BytesBuilder();
    out.addByte(1);
    out.addByte(nonce.length);
    out.add(nonce);
    out.addByte(mac.length);
    out.add(mac);
    out.add(cipher);
    return out.toBytes();
  }

  static Future<Uint8List> _open(Uint8List sealed) async {
    if (sealed.isEmpty || sealed[0] != 1) {
      throw const FormatException('Unknown vault blob');
    }
    var offset = 1;
    final nonceLen = sealed[offset++];
    final nonce = sealed.sublist(offset, offset + nonceLen);
    offset += nonceLen;
    final macLen = sealed[offset++];
    final mac = sealed.sublist(offset, offset + macLen);
    offset += macLen;
    final cipher = sealed.sublist(offset);
    final key = await _key();
    return Uint8List.fromList(
      await _aes.decrypt(
        SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
      ),
    );
  }
}
