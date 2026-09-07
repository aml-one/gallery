import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// AES-GCM blob shared by vault files, sealed albums, and MessageMe download.
/// Layout: version(1) nonceLen nonce macLen mac ciphertext.
class AlbumCrypto {
  AlbumCrypto._();

  static final _aes = AesGcm.with256bits();

  static Future<SecretKey> newKey() => _aes.newSecretKey();

  static SecretKey keyFromBytes(List<int> bytes) {
    if (bytes.length != 32) {
      throw const FormatException('Album key must be 32 bytes');
    }
    return SecretKey(bytes);
  }

  static Future<Uint8List> seal(Uint8List plain, SecretKey key) async {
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

  static Future<Uint8List> open(Uint8List sealed, SecretKey key) async {
    if (sealed.isEmpty || sealed[0] != 1) {
      throw const FormatException('Unknown gallery blob');
    }
    var offset = 1;
    final nonceLen = sealed[offset++];
    final nonce = sealed.sublist(offset, offset + nonceLen);
    offset += nonceLen;
    final macLen = sealed[offset++];
    final mac = sealed.sublist(offset, offset + macLen);
    offset += macLen;
    final cipher = sealed.sublist(offset);
    return Uint8List.fromList(
      await _aes.decrypt(
        SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
      ),
    );
  }

  static String keyToUrl(List<int> bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static Uint8List keyFromUrl(String raw) {
    var s = raw.replaceAll('-', '+').replaceAll('_', '/');
    final pad = s.length % 4;
    if (pad != 0) s = s.padRight(s.length + (4 - pad), '=');
    return Uint8List.fromList(base64Decode(s));
  }
}
