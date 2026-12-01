import 'package:consumo_interno/infrastructure/local/database_encryption.dart';

class MemoryDatabaseEncryptionKeyStore implements DatabaseEncryptionKeyStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String name) async => values[name];

  @override
  Future<void> write(String name, String value) async {
    values[name] = value;
  }
}
