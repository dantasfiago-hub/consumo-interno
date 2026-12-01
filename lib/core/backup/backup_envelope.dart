import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as cryptography;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const backupAppVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.7.6+17',
);

abstract interface class BackupKeyStore {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
}

class SecureBackupKeyStore implements BackupKeyStore {
  final FlutterSecureStorage storage;

  const SecureBackupKeyStore({this.storage = const FlutterSecureStorage()});

  @override
  Future<String?> read(String name) => storage.read(key: 'backup_$name');

  @override
  Future<void> write(String name, String value) =>
      storage.write(key: 'backup_$name', value: value);
}

class BackupVerification {
  final String content;
  final int envelopeVersion;
  final bool authenticated;
  final Map<String, dynamic> metadata;

  const BackupVerification({
    required this.content,
    required this.envelopeVersion,
    required this.authenticated,
    this.metadata = const {},
  });
}

class BackupKeyUnavailableException implements Exception {
  final String message;
  const BackupKeyUnavailableException(this.message);

  @override
  String toString() => message;
}

class BackupConfirmationRequiredException implements Exception {
  const BackupConfirmationRequiredException();

  @override
  String toString() =>
      'Este backup não está autenticado. Um administrador precisa confirmar a restauração.';
}

class BackupRestoreCancelledException implements Exception {
  const BackupRestoreCancelledException();

  @override
  String toString() => 'Restauração cancelada.';
}

Future<String> createBackupEnvelope({
  required String backup,
  required String binding,
  required String store,
  required String device,
  required DateTime createdAt,
  required BackupKeyStore keyStore,
  String? expectedKeyId,
}) async {
  final keyId = await keyStore.read('aes_current');
  if (keyId == null && expectedKeyId != null ||
      keyId != null && expectedKeyId != null && keyId != expectedKeyId) {
    throw const BackupKeyUnavailableException(
      'A chave de criptografia dos backups foi perdida ou substituída.',
    );
  }
  late final String activeKeyId;
  late final List<int> key;
  if (keyId == null) {
    key = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    activeKeyId = _keyId(key);
    await keyStore.write('aes_$activeKeyId', base64Encode(key));
    await keyStore.write('aes_current', activeKeyId);
  } else {
    if (!_validKeyId(keyId)) {
      throw const BackupKeyUnavailableException(
        'O identificador da chave de backup local está inválido.',
      );
    }
    activeKeyId = keyId;
    final stored = await keyStore.read('aes_$activeKeyId');
    if (stored == null) {
      throw const BackupKeyUnavailableException(
        'A chave de criptografia dos backups foi perdida. Não será criada uma chave substituta automaticamente.',
      );
    }
    try {
      key = base64Decode(stored);
    } on FormatException {
      throw const BackupKeyUnavailableException(
        'A chave de criptografia dos backups está corrompida.',
      );
    }
    if (key.length != 32 ||
        !_validKeyId(activeKeyId) ||
        _keyId(key) != activeKeyId) {
      throw const BackupKeyUnavailableException(
        'A chave de criptografia dos backups foi alterada.',
      );
    }
  }

  final fields = _encryptedFields(
    keyId: activeKeyId,
    binding: binding,
    store: store,
    device: device,
    createdAt: createdAt.toUtc().toIso8601String(),
  );
  final nonce = List<int>.generate(
    cryptography.AesGcm.defaultNonceLength,
    (_) => Random.secure().nextInt(256),
  );
  final secretBox = await cryptography.AesGcm.with256bits().encrypt(
    utf8.encode(backup),
    secretKey: cryptography.SecretKey(key),
    nonce: nonce,
    aad: utf8.encode(jsonEncode(fields)),
  );
  return jsonEncode({
    ...fields,
    'nonce': base64Encode(secretBox.nonce),
    'ciphertext': base64Encode(secretBox.cipherText),
    'tag': base64Encode(secretBox.mac.bytes),
  });
}

Future<BackupVerification> verifyBackupEnvelope(
  String envelope, {
  required BackupKeyStore keyStore,
}) async {
  final decoded = jsonDecode(envelope);
  if (decoded is! Map) {
    return BackupVerification(
      content: envelope,
      envelopeVersion: 0,
      authenticated: false,
    );
  }
  final data = Map<String, dynamic>.from(decoded);
  if (!data.containsKey('envelope_version')) {
    return BackupVerification(
      content: envelope,
      envelopeVersion: 0,
      authenticated: false,
    );
  }
  final version = data['envelope_version'];
  if (version is int && version == 1) {
    if (!_hasExactKeys(data, const {'envelope_version', 'sha256', 'backup'}) ||
        data['backup'] is! String ||
        data['sha256'] is! String ||
        !_constantTimeEquals(
          sha256.convert(utf8.encode(data['backup'] as String)).bytes,
          _decodeHex(data['sha256'] as String),
        )) {
      throw const FormatException(
        'Backup corrompido: a verificação de integridade do formato antigo falhou.',
      );
    }
    return BackupVerification(
      content: data['backup'] as String,
      envelopeVersion: 1,
      authenticated: false,
    );
  }
  if (version is! int || version != 2) {
    if (version != 3) {
      throw const FormatException(
        'Versão de envelope de backup não suportada.',
      );
    }
    return _verifyEncryptedEnvelope(data, keyStore);
  }
  const expectedKeys = {
    'envelope_version',
    'key_id',
    'binding',
    'store',
    'device',
    'created_at',
    'app_version',
    'backup',
    'hmac_sha256',
  };
  if (!_hasExactKeys(data, expectedKeys) ||
      data['key_id'] is! String ||
      data['binding'] is! String ||
      data['store'] is! String ||
      data['device'] is! String ||
      data['created_at'] is! String ||
      DateTime.tryParse(data['created_at'] as String) == null ||
      data['app_version'] is! String ||
      (data['app_version'] as String).isEmpty ||
      data['backup'] is! String ||
      data['hmac_sha256'] is! String ||
      !_validKeyId(data['key_id'] as String)) {
    throw const FormatException('Envelope de backup v2 inválido.');
  }

  final keyId = data['key_id'] as String;
  final storedKey = await keyStore.read('hmac_$keyId');
  if (storedKey == null) {
    throw const BackupKeyUnavailableException(
      'A chave deste backup não está disponível neste aparelho. A restauração entre aparelhos com backup v2 ainda exige a chave original.',
    );
  }
  late final List<int> key;
  try {
    key = base64Decode(storedKey);
  } on FormatException {
    throw const BackupKeyUnavailableException(
      'A chave local de autenticação está corrompida.',
    );
  }
  if (key.length != 32 || _keyId(key) != keyId) {
    throw const BackupKeyUnavailableException(
      'A chave local de autenticação foi alterada.',
    );
  }
  final payload = _authenticatedFields(
    keyId: keyId,
    binding: data['binding'] as String,
    store: data['store'] as String,
    device: data['device'] as String,
    createdAt: data['created_at'] as String,
    backup: data['backup'] as String,
    appVersion: data['app_version'] as String,
  );
  final expected = Hmac(
    sha256,
    key,
  ).convert(utf8.encode(jsonEncode(payload))).bytes;
  if (!_constantTimeEquals(
    expected,
    _decodeHex(data['hmac_sha256'] as String),
  )) {
    throw const FormatException(
      'Backup adulterado: a autenticação HMAC-SHA256 não confere.',
    );
  }
  return BackupVerification(
    content: data['backup'] as String,
    envelopeVersion: 2,
    authenticated: true,
    metadata: {
      'binding': data['binding'],
      'store': data['store'],
      'device': data['device'],
      'created_at': data['created_at'],
      'app_version': data['app_version'],
    },
  );
}

Future<BackupVerification> _verifyEncryptedEnvelope(
  Map<String, dynamic> data,
  BackupKeyStore keyStore,
) async {
  const expectedKeys = {
    'envelope_version',
    'key_id',
    'binding',
    'store',
    'device',
    'created_at',
    'app_version',
    'nonce',
    'ciphertext',
    'tag',
  };
  if (!_hasExactKeys(data, expectedKeys) ||
      data['key_id'] is! String ||
      data['binding'] is! String ||
      data['store'] is! String ||
      data['device'] is! String ||
      data['created_at'] is! String ||
      DateTime.tryParse(data['created_at'] as String) == null ||
      data['app_version'] is! String ||
      (data['app_version'] as String).isEmpty ||
      data['nonce'] is! String ||
      data['ciphertext'] is! String ||
      data['tag'] is! String ||
      !_validKeyId(data['key_id'] as String)) {
    throw const FormatException('Envelope de backup v3 inválido.');
  }

  final keyId = data['key_id'] as String;
  final storedKey = await keyStore.read('aes_$keyId');
  if (storedKey == null) {
    throw const BackupKeyUnavailableException(
      'A chave deste backup cifrado não está disponível neste aparelho. A restauração entre aparelhos ainda exige uma exportação portátil protegida por senha.',
    );
  }
  late final List<int> key;
  late final List<int> nonce;
  late final List<int> cipherText;
  late final List<int> tag;
  try {
    key = base64Decode(storedKey);
    nonce = base64Decode(data['nonce'] as String);
    cipherText = base64Decode(data['ciphertext'] as String);
    tag = base64Decode(data['tag'] as String);
  } on FormatException {
    throw const BackupKeyUnavailableException(
      'A chave ou o conteúdo cifrado do backup está corrompido.',
    );
  }
  if (key.length != 32 ||
      _keyId(key) != keyId ||
      nonce.length != cryptography.AesGcm.defaultNonceLength ||
      tag.length != 16) {
    throw const BackupKeyUnavailableException(
      'A chave ou os parâmetros de criptografia do backup são inválidos.',
    );
  }

  final fields = _encryptedFields(
    keyId: keyId,
    binding: data['binding'] as String,
    store: data['store'] as String,
    device: data['device'] as String,
    createdAt: data['created_at'] as String,
    appVersion: data['app_version'] as String,
  );
  late final List<int> plaintext;
  try {
    plaintext = await cryptography.AesGcm.with256bits().decrypt(
      cryptography.SecretBox(
        cipherText,
        nonce: nonce,
        mac: cryptography.Mac(tag),
      ),
      secretKey: cryptography.SecretKey(key),
      aad: utf8.encode(jsonEncode(fields)),
    );
  } on cryptography.SecretBoxAuthenticationError {
    throw const FormatException(
      'Backup adulterado: a autenticação AES-GCM não confere.',
    );
  }
  return BackupVerification(
    content: utf8.decode(plaintext),
    envelopeVersion: 3,
    authenticated: true,
    metadata: {
      'key_id': keyId,
      'binding': data['binding'],
      'store': data['store'],
      'device': data['device'],
      'created_at': data['created_at'],
      'app_version': data['app_version'],
    },
  );
}

Map<String, dynamic> _authenticatedFields({
  required String keyId,
  required String binding,
  required String store,
  required String device,
  required String createdAt,
  required String backup,
  String appVersion = backupAppVersion,
}) => {
  'envelope_version': 2,
  'key_id': keyId,
  'binding': binding,
  'store': store,
  'device': device,
  'created_at': createdAt,
  'app_version': appVersion,
  'backup': backup,
};

Map<String, dynamic> _encryptedFields({
  required String keyId,
  required String binding,
  required String store,
  required String device,
  required String createdAt,
  String appVersion = backupAppVersion,
}) => {
  'envelope_version': 3,
  'key_id': keyId,
  'binding': binding,
  'store': store,
  'device': device,
  'created_at': createdAt,
  'app_version': appVersion,
};

String _keyId(List<int> key) => sha256.convert(key).toString().substring(0, 16);

bool _validKeyId(String value) => RegExp(r'^[a-f0-9]{16}$').hasMatch(value);

bool _hasExactKeys(Map<String, dynamic> data, Set<String> expected) =>
    data.length == expected.length && data.keys.toSet().containsAll(expected);

List<int> _decodeHex(String value) {
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(value)) return const [];
  return List<int>.generate(
    32,
    (index) => int.parse(value.substring(index * 2, index * 2 + 2), radix: 16),
  );
}

bool _constantTimeEquals(List<int> left, List<int> right) {
  var difference = left.length ^ right.length;
  final length = max(left.length, right.length);
  for (var index = 0; index < length; index++) {
    difference |=
        (index < left.length ? left[index] : 0) ^
        (index < right.length ? right[index] : 0);
  }
  return difference == 0;
}
