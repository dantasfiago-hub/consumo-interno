import 'dart:convert';
import 'dart:io';

import 'package:consumo_interno/infrastructure/local/database.dart';
import 'package:consumo_interno/infrastructure/local/database_encryption.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/memory_database_encryption_key_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Migra, valida, reabre e preserva dados no banco cifrado', () async {
    final directory = await Directory.systemTemp.createTemp('encrypted-db-');
    final legacyFile = File(p.join(directory.path, 'consumo.sqlite'));
    final encryptedFile = File(
      p.join(directory.path, 'consumo.sqlite.encrypted'),
    );
    final keys = MemoryDatabaseEncryptionKeyStore();
    final legacy = LocalDatabase(NativeDatabase(legacyFile));
    await legacy.setSetting('operator', 'Operadora');
    await legacy.setSetting('entity_cursor', '42');
    await legacy.customStatement(
      'INSERT INTO records(kind,id,code,body,search_text) VALUES(?,?,?,?,?)',
      ['product', 'p1', '001', '{"id":"p1","code":"001"}', null],
    );
    await legacy.customStatement(
      'INSERT INTO outbox(op_id,kind,entity_id,expected_version,body,error) VALUES(?,?,?,?,?,?)',
      ['op1', 'product', 'p1', 1, '{"id":"p1"}', null],
    );
    await legacy.close();

    LocalDatabase? encrypted;
    LocalDatabase? reopened;
    try {
      encrypted = await LocalDatabase.open(
        supportDirectory: directory,
        encryptionKeyStore: keys,
      );
      expect(encrypted.encryptionMigrationWarning, isNull);
      expect(await encrypted.setting('operator'), 'Operadora');
      expect(await encrypted.setting('entity_cursor'), '42');
      expect((await encrypted.record('product', 'p1'))?['code'], '001');
      expect((await encrypted.pending()).single['op_id'], 'op1');
      expect(keys.values, contains('cipher_key'));
      expect(
        utf8.decode(
          await encryptedFile.openRead(0, 16).first,
          allowMalformed: true,
        ),
        isNot('SQLite format 3\u0000'),
      );
      expect(await legacyFile.exists(), isFalse);
      await encrypted.close();
      encrypted = null;

      reopened = await LocalDatabase.open(
        supportDirectory: directory,
        encryptionKeyStore: keys,
      );
      expect(await reopened.setting('operator'), 'Operadora');
      expect(await reopened.setting('entity_cursor'), '42');
      expect((await reopened.record('product', 'p1'))?['code'], '001');
      expect((await reopened.pending()).single['op_id'], 'op1');
      expect(await legacyFile.exists(), isFalse);
    } finally {
      await encrypted?.close();
      await reopened?.close();
      await directory.delete(recursive: true);
    }
  });

  test('Falha antes da troca mantém o banco original acessível', () async {
    final directory = await Directory.systemTemp.createTemp(
      'encrypted-db-failure-',
    );
    final legacyFile = File(p.join(directory.path, 'consumo.sqlite'));
    final encryptedFile = File(
      p.join(directory.path, 'consumo.sqlite.encrypted'),
    );
    final keys = MemoryDatabaseEncryptionKeyStore();
    final legacy = LocalDatabase(NativeDatabase(legacyFile));
    await legacy.setSetting('operator', 'Original');
    await legacy.close();

    LocalDatabase? fallback;
    try {
      fallback = await LocalDatabase.open(
        supportDirectory: directory,
        encryptionKeyStore: keys,
        beforeEncryptionSwap: () async {
          throw StateError('Falha simulada após validar a cópia.');
        },
      );

      expect(fallback.encryptionMigrationWarning, contains('sem criptografia'));
      expect(await fallback.setting('operator'), 'Original');
      expect(
        utf8.decode(
          await legacyFile.openRead(0, 16).first,
          allowMalformed: true,
        ),
        'SQLite format 3\u0000',
      );
      expect(await File('${encryptedFile.path}.tmp').exists(), isFalse);
      expect(await encryptedFile.exists(), isFalse);
    } finally {
      await fallback?.close();
      await directory.delete(recursive: true);
    }
  });

  test('Arquivo cifrado sem a chave não cria uma chave substituta', () async {
    final directory = await Directory.systemTemp.createTemp(
      'encrypted-db-no-key-',
    );
    final legacyFile = File(p.join(directory.path, 'consumo.sqlite'));
    final encryptedFile = File(
      p.join(directory.path, 'consumo.sqlite.encrypted'),
    );
    final keys = MemoryDatabaseEncryptionKeyStore();
    final source = LocalDatabase(NativeDatabase(legacyFile));
    await source.setSetting('operator', 'Preservado');
    await source.close();

    final encrypted = await LocalDatabase.open(
      supportDirectory: directory,
      encryptionKeyStore: keys,
    );
    await encrypted.close();
    final encryptedBytes = await encryptedFile.readAsBytes();

    await expectLater(
      LocalDatabase.open(
        supportDirectory: directory,
        encryptionKeyStore: MemoryDatabaseEncryptionKeyStore(),
      ),
      throwsA(isA<DatabaseEncryptionKeyUnavailableException>()),
    );
    expect(await encryptedFile.readAsBytes(), encryptedBytes);
    expect(keys.values, contains('cipher_key'));
    await directory.delete(recursive: true);
  });
}
