import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

class CryptoService {
  static final _x25519 = X25519();
  static final _cipher = Chacha20.poly1305Aead();

  static Future<Map<String, String>> generateIdentity() async {
    final keyPair = await _x25519.newKeyPair();
    final privateBytes = await keyPair.extractPrivateKeyBytes();
    final publicKey = await keyPair.extractPublicKey();
    final pubBytes = publicKey.bytes;

    final hash = await Sha256().hash(pubBytes);
    final hex = hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    final userId = 'FAM-${hex.substring(0, 4)}-${hex.substring(4, 8)}';

    return {
      'id': userId,
      'privateKey': base64Encode(privateBytes),
      'publicKey': base64Encode(pubBytes),
    };
  }

  static Future<SecretKey> deriveSharedSecret(String myPrivB64, String peerPubB64) async {
    final privBytes = base64Decode(myPrivB64);
    final pubBytes = base64Decode(peerPubB64);
    final keyPair = await _x25519.newKeyPairFromSeed(privBytes);
    final remotePub = SimplePublicKey(pubBytes, type: KeyPairType.x25519);
    return await _x25519.sharedSecretKey(keyPair: keyPair, remotePublicKey: remotePub);
  }

  static Future<String> encryptMessage(String plainText, SecretKey sharedSecret) async {
    final nonce = List<int>.generate(12, (_) => Random.secure().nextInt(256));
    final secretBox = await _cipher.encrypt(
      utf8.encode(plainText),
      secretKey: sharedSecret,
      nonce: nonce,
    );
    final combined = Uint8List.fromList([
      ...secretBox.nonce,
      ...secretBox.mac.bytes,
      ...secretBox.cipherText,
    ]);
    return base64Encode(combined);
  }

  static Future<String> decryptMessage(String cipherB64, SecretKey sharedSecret) async {
    final data = base64Decode(cipherB64);
    final nonce = data.sublist(0, 12);
    final mac = Mac(data.sublist(12, 28));
    final cipherText = data.sublist(28);

    final secretBox = SecretBox(cipherText, nonce: nonce, mac: mac);
    final clearBytes = await _cipher.decrypt(secretBox, secretKey: sharedSecret);
    return utf8.decode(clearBytes);
  }
}
