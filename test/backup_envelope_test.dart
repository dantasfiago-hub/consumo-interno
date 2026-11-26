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
    'Envelope v2 autenticado é restaurado no aparelho que possui a chave',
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

  test('Adulteração e hash recalculado não autenticam o conteúdo', () async {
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
      final content =
          jsonDecode(envelope['backup'] as String) as Map<String, dynamic>;
      content['preferences']['favorites'] = '["adulterado"]';
      final changedContent = jsonEncode(content);
      envelope['backup'] = changedContent;
      await expectLater(
        restored.restore(jsonEncode(envelope)),
        throwsFormatException,
      );

      envelope['sha256'] = sha256
          .convert(utf8.encode(changedContent))
          .toString();
      await expectLater(
        restored.restore(jsonEncode(envelope)),
        throwsFormatException,
      );
      expect(await restored.setting('favorites'), isNull);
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

  test('Chave ausente ou substituída recusa envelope v2', () async {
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

      final keyId = (await keys.read('hmac_current'))!;
      await keys.write('hmac_$keyId', base64Encode(List<int>.filled(32, 7)));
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
    'Ordem dos campos não altera HMAC e campos extras são recusados',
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
