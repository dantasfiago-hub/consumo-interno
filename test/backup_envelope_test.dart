import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:consumo_interno/core/backup/backup_envelope.dart';

void main() {
  const backup = '{"format":1,"products":[],"consumptions":[],"outbox":[]}';

  test('verifica envelope v1 e devolve o conteúdo original', () {
    final envelope = jsonEncode({
      'envelope_version': 1,
      'sha256': sha256.convert(utf8.encode(backup)).toString(),
      'backup': backup,
    });

    expect(verifyBackupEnvelope(envelope), backup);
  });

  test('rejeita envelope v1 corrompido', () {
    final envelope = jsonEncode({
      'envelope_version': 1,
      'sha256': sha256.convert(utf8.encode(backup)).toString(),
      'backup': '{"conteudo":"adulterado"}',
    });

    expect(() => verifyBackupEnvelope(envelope), throwsFormatException);
  });

  test('continua aceitando backups sem envelope', () {
    expect(verifyBackupEnvelope(backup), backup);
  });
}
