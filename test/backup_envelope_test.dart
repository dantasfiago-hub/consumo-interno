import 'dart:convert';

import 'package:consumo_interno/core/backup/backup_envelope.dart';
import 'package:consumo_interno/infrastructure/local/database.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_backup_key_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Envelope AES-GCM v3 é restaurado no aparelho que possui a chave',
    () async {
      final keys = MemoryBackupKeyStore();
      final source = LocalDatabase(
        NativeDatabase.memory(),
        backupKeyStore: keys,
      );
      final restored = LocalDatabase(
        NativeDatabase.memory(),
        backupKeyStore: keys,
      );
      try {
        await source.setSetting('favorites', '["produto"]');
        final envelope = await source.authenticatedBackup();
        final decoded = jsonDecode(envelope) as Map<String, dynamic>;
        expect(decoded['envelope_version'], 3);
        expect(decoded, isNot(contains('backup')));
        expect(decoded['ciphertext'], isNot(contains('favorites')));

        await restored.restore(envelope);

        expect(await restored.setting('favorites'), '["produto"]');
        expect(
          await restored.setting('backup_restore_last_authentication'),
          'authenticated',
        );
        expect(await restored.records('backup_restore_audit'), isEmpty);
      } finally {
        await source.close();
        await restored.close();
      }
    },
  );

  test('Conteúdo cifrado e tag adulterados são recusados', () async {
    final keys = MemoryBackupKeyStore();
    final source = LocalDatabase(NativeDatabase.memory(), backupKeyStore: keys);
    final restored = LocalDatabase(
      NativeDatabase.memory(),
      backupKeyStore: keys,
    );
    try {
      final envelope =
          jsonDecode(await source.authenticatedBackup())
              as Map<String, dynamic>;
      final ciphertext = envelope['ciphertext'] as String;
      envelope['ciphertext'] =
          '${ciphertext[0] == 'A' ? 'B' : 'A'}${ciphertext.substring(1)}';
      await expectLater(
        restored.restore(jsonEncode(envelope)),
        throwsFormatException,
      );

      final valid =
          jsonDecode(await source.authenticatedBackup())
              as Map<String, dynamic>;
      valid['tag'] = base64Encode(List<int>.filled(16, 0));
      await expectLater(
        restored.restore(jsonEncode(valid)),
        throwsFormatException,
      );
      expect(await restored.setting('favorites'), isNull);
    } finally {
      await source.close();
      await restored.close();
    }
  });

  test('Envelope HMAC v2 legado continua legível', () async {
    final keys = MemoryBackupKeyStore();
    final source = LocalDatabase(NativeDatabase.memory(), backupKeyStore: keys);
    final restored = LocalDatabase(
      NativeDatabase.memory(),
      backupKeyStore: keys,
    );
    try {
      await source.setSetting('favorites', '["legado"]');
      final key = List<int>.generate(32, (index) => index);
      final keyId = sha256.convert(key).toString().substring(0, 16);
      await keys.write('hmac_$keyId', base64Encode(key));
      final fields = {
        'envelope_version': 2,
        'key_id': keyId,
        'binding': '',
        'store': '',
        'device': '',
        'created_at': DateTime.utc(2026).toIso8601String(),
        'app_version': backupAppVersion,
        'backup': await source.backup(),
      };
      final hmac = Hmac(
        sha256,
        key,
      ).convert(utf8.encode(jsonEncode(fields))).toString();
      final verification = await verifyBackupEnvelope(
        jsonEncode({...fields, 'hmac_sha256': hmac}),
        keyStore: keys,
      );
      expect(verification.envelopeVersion, 2);
      expect(verification.authenticated, isTrue);

      await restored.restore(jsonEncode({...fields, 'hmac_sha256': hmac}));
      expect(await restored.setting('favorites'), '["legado"]');
    } finally {
      await source.close();
      await restored.close();
    }
  });

  test(
    'Versão antiga e arquivo sem envelope exigem confirmação e são auditados',
    () async {
      final keys = MemoryBackupKeyStore();
      final source = LocalDatabase(
        NativeDatabase.memory(),
        backupKeyStore: keys,
      );
      final rawRestore = LocalDatabase(
        NativeDatabase.memory(),
        backupKeyStore: keys,
      );
      final legacyRestore = LocalDatabase(
        NativeDatabase.memory(),
        backupKeyStore: keys,
      );
      try {
        await source.setSetting('favorites', '["original"]');
        final content = await source.backup();
        final parsed = jsonDecode(content) as Map<String, dynamic>;
        parsed['preferences']['favorites'] = '["recalculado"]';
        final changedContent = jsonEncode(parsed);
        final legacy = jsonEncode({
          'envelope_version': 1,
          'sha256': sha256.convert(utf8.encode(changedContent)).toString(),
          'backup': changedContent,
        });

        await expectLater(
          rawRestore.restore(content),
          throwsA(isA<BackupConfirmationRequiredException>()),
        );
        await expectLater(
          rawRestore.restore(
            content,
            confirmUnauthenticated: () async => false,
          ),
          throwsA(isA<BackupRestoreCancelledException>()),
        );
        await rawRestore.restore(
          content,
          confirmUnauthenticated: () async => true,
          source: 'cópia local',
        );
        await legacyRestore.restore(
          legacy,
          confirmUnauthenticated: () async => true,
          source: 'arquivo escolhido',
        );

        expect(await rawRestore.setting('favorites'), '["original"]');
        expect(await legacyRestore.setting('favorites'), '["recalculado"]');
        for (final db in [rawRestore, legacyRestore]) {
          expect(
            (await db.records('backup_restore_audit')).single['action'],
            'backup_restore_legacy_confirmed',
          );
          expect(
            await db.setting('backup_restore_last_authentication'),
            'unauthenticated',
          );
        }
      } finally {
        await source.close();
        await rawRestore.close();
        await legacyRestore.close();
      }
    },
  );

  test('Chave ausente ou substituída recusa envelope v3', () async {
    final keys = MemoryBackupKeyStore();
    final source = LocalDatabase(NativeDatabase.memory(), backupKeyStore: keys);
    final missingKeyStore = MemoryBackupKeyStore();
    final missingKey = LocalDatabase(
      NativeDatabase.memory(),
      backupKeyStore: missingKeyStore,
    );
    try {
      final envelope = await source.authenticatedBackup();
      await expectLater(
        missingKey.restore(envelope),
        throwsA(isA<BackupKeyUnavailableException>()),
      );

      final keyId = (await keys.read('aes_current'))!;
      await keys.write('aes_$keyId', base64Encode(List<int>.filled(32, 7)));
      await expectLater(
        verifyBackupEnvelope(envelope, keyStore: keys),
        throwsA(isA<BackupKeyUnavailableException>()),
      );
      keys.values.clear();
      await expectLater(
        source.authenticatedBackup(),
        throwsA(isA<BackupKeyUnavailableException>()),
      );
    } finally {
      await source.close();
      await missingKey.close();
    }
  });

  test(
    'Ordem dos campos não altera AES-GCM e campos extras são recusados',
    () async {
      final keys = MemoryBackupKeyStore();
      final source = LocalDatabase(
        NativeDatabase.memory(),
        backupKeyStore: keys,
      );
      try {
        final envelope =
            jsonDecode(await source.authenticatedBackup())
                as Map<String, dynamic>;
        final reordered = Map<String, dynamic>.fromEntries(
          envelope.entries.toList().reversed,
        );
        expect(
          (await verifyBackupEnvelope(
            jsonEncode(reordered),
            keyStore: keys,
          )).authenticated,
          isTrue,
        );

        reordered['unexpected'] = 'injected';
        await expectLater(
          verifyBackupEnvelope(jsonEncode(reordered), keyStore: keys),
          throwsFormatException,
        );
      } finally {
        await source.close();
      }
    },
  );
}
