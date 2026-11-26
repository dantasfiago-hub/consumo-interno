import 'package:consumo_interno/core/backup/backup_envelope.dart';

class MemoryBackupKeyStore implements BackupKeyStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String name) async => values[name];

  @override
  Future<void> write(String name, String value) async {
    values[name] = value;
  }
}
