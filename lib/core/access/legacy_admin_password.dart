import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

Future<void> removeLegacyAdminPassword(String binding) async {
  final key = 'admin_guard_${sha256.convert(utf8.encode(binding))}';
  const storage = FlutterSecureStorage();
  await storage.delete(key: key);
  await storage.delete(key: '${key}_lock');
}
