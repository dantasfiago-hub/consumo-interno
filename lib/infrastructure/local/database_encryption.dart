import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqlite3/sqlite3.dart';

abstract interface class DatabaseEncryptionKeyStore {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
}

class SecureDatabaseEncryptionKeyStore implements DatabaseEncryptionKeyStore {
  final FlutterSecureStorage storage;

  const SecureDatabaseEncryptionKeyStore({
    this.storage = const FlutterSecureStorage(),
  });

  @override
  Future<String?> read(String name) => storage.read(key: 'database_$name');

  @override
  Future<void> write(String name, String value) =>
      storage.write(key: 'database_$name', value: value);
}

class DatabaseEncryptionKeyUnavailableException implements Exception {
  const DatabaseEncryptionKeyUnavailableException();

  @override
  String toString() =>
      'A chave do banco cifrado não está disponível. Não reinstale nem apague os dados; restaure a chave ou recupere os dados pela nuvem.';
}

const _sqliteHeader = 'SQLite format 3\u0000';

Future<String> prepareEncryptedDatabase(
  File legacyFile,
  File encryptedFile, {
  required DatabaseEncryptionKeyStore keyStore,
  Future<void> Function()? beforeSwap,
}) async {
  final legacyExists = await legacyFile.exists();
  if (await encryptedFile.exists()) {
    return _readKey(keyStore, allowCreate: false);
  }
  if (legacyExists && !await isPlaintextDatabaseFile(legacyFile)) {
    throw StateError('O banco legado não possui um formato SQLite válido.');
  }
  final key = await _readKey(keyStore, allowCreate: true);
  if (!legacyExists) return key;

  final migrationFile = File('${encryptedFile.path}.tmp');
  if (await migrationFile.exists()) {
    if (await FileSystemEntity.type(migrationFile.path) !=
        FileSystemEntityType.file) {
      throw StateError('O caminho temporário da migração não é um arquivo.');
    }
    await migrationFile.delete();
  }
  await _copyAndVerifyEncrypted(legacyFile, migrationFile, key);
  await beforeSwap?.call();

  await migrationFile.rename(encryptedFile.path);
  return key;
}

Future<void> rollbackDatabaseEncryption(
  File legacyFile,
  File encryptedFile,
) async {
  if (await legacyFile.exists() &&
      await isPlaintextDatabaseFile(legacyFile) &&
      await encryptedFile.exists()) {
    await encryptedFile.delete();
  }
  final migrationFile = File('${encryptedFile.path}.tmp');
  if (await migrationFile.exists() &&
      await FileSystemEntity.type(migrationFile.path) ==
          FileSystemEntityType.file) {
    await migrationFile.delete();
  }
}

Future<void> finishDatabaseEncryption(
  File legacyFile,
  File encryptedFile,
) async {
  if (await encryptedFile.exists() && await legacyFile.exists()) {
    for (final suffix in ['-wal', '-shm']) {
      final sidecar = File('${legacyFile.path}$suffix');
      if (await sidecar.exists()) await sidecar.delete();
    }
    await legacyFile.delete();
  }
}

Future<bool> isPlaintextDatabaseFile(File file) async {
  if (!await file.exists() || await file.length() == 0) return true;
  final bytes = await file.openRead(0, _sqliteHeader.length).first;
  return utf8.decode(bytes, allowMalformed: true) == _sqliteHeader;
}

Future<String> _readKey(
  DatabaseEncryptionKeyStore keyStore, {
  required bool allowCreate,
}) async {
  final stored = await keyStore.read('cipher_key');
  if (stored != null) {
    late final List<int> bytes;
    try {
      bytes = base64Decode(stored);
    } on FormatException {
      throw const DatabaseEncryptionKeyUnavailableException();
    }
    if (bytes.length != 32) {
      throw const DatabaseEncryptionKeyUnavailableException();
    }
    return base64Encode(bytes);
  }
  if (!allowCreate) {
    throw const DatabaseEncryptionKeyUnavailableException();
  }
  final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
  final value = base64Encode(bytes);
  await keyStore.write('cipher_key', value);
  return value;
}

Future<void> _copyAndVerifyEncrypted(
  File sourceFile,
  File targetFile,
  String key,
) async {
  Database? source;
  Database? target;
  var stage = 'abrindo o banco original';
  try {
    source = sqlite3.open(sourceFile.path);
    source.execute('PRAGMA busy_timeout = 5000');
    stage = 'checando e consolidando o banco original';
    source.select('PRAGMA wal_checkpoint(TRUNCATE)');
    _checkIntegrity(source);

    target = sqlite3.open(targetFile.path);
    stage = 'copiando os dados';
    await source.backup(target, nPage: 128).drain();
    stage = 'cifrando a cópia';
    target.execute("PRAGMA cipher = 'sqlcipher'");
    target.execute("PRAGMA rekey = '$key'");
    _checkIntegrity(target);
    target.close();
    target = null;

    stage = 'abrindo a cópia para validação';
    target = sqlite3.open(targetFile.path);
    _enableEncryption(target, key);
    stage = 'validando a cópia cifrada';
    _checkIntegrity(target);
    if (_databaseSnapshot(source) != _databaseSnapshot(target)) {
      throw StateError('A cópia cifrada não corresponde ao banco original.');
    }
  } on SqliteException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      StateError('Falha ao $stage: $error'),
      stackTrace,
    );
  } finally {
    target?.close();
    source?.close();
  }

  final bytes = await targetFile.openRead(0, _sqliteHeader.length).first;
  if (utf8.decode(bytes, allowMalformed: true) == _sqliteHeader) {
    throw StateError('A cópia criada não está cifrada.');
  }
}

void enableDatabaseEncryption(Database database, String key) =>
    _enableEncryption(database, key);

void _enableEncryption(Database database, String key) {
  database.execute("PRAGMA cipher = 'sqlcipher'");
  database.execute("PRAGMA key = '$key'");
}

void _checkIntegrity(Database database) {
  final result = database.select('PRAGMA quick_check');
  if (result.isEmpty || result.any((row) => row.values.first != 'ok')) {
    throw StateError('A verificação de integridade do banco falhou.');
  }
}

String _databaseSnapshot(Database database) {
  final tables = database
      .select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .map((row) => row['name'] as String)
      .toList();
  final snapshot = <String, Object?>{};
  for (final table in tables) {
    final quoted = '"${table.replaceAll('"', '""')}"';
    final count = database.select('SELECT COUNT(*) AS count FROM $quoted');
    final sample = database.select(
      'SELECT * FROM $quoted ORDER BY rowid LIMIT 1',
    );
    snapshot[table] = {
      'count': count.single['count'],
      'sample': sample.isEmpty ? null : sample.first.values,
    };
  }
  return jsonEncode(snapshot);
}
