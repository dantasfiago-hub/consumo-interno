import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:consumo_interno/app/app_state.dart';
import 'package:consumo_interno/app/app.dart';
import 'package:consumo_interno/infrastructure/local/database.dart';
import 'package:consumo_interno/infrastructure/cloud/cloud_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'Ativação sem e-mail reutiliza identidade e aparelho após perder a resposta',
    () async {
      final db = LocalDatabase(NativeDatabase.memory());
      var signups = 0, claims = 0;
      final devices = <String>[];
      final client = MockClient((request) async {
        if (request.url.path.contains('/auth/')) {
          if (request.url.path.endsWith('/signup')) {
            signups++;
            expect(jsonDecode(request.body), isEmpty);
          } else {
            expect(jsonDecode(request.body)['refresh_token'], 'refresh');
          }
          return http.Response(
            jsonEncode({
              'access_token': 'token',
              'refresh_token': 'refresh',
              'user': {'id': '22222222-2222-4222-8222-222222222222'},
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/activate_sector_device')) {
          final body = jsonDecode(request.body);
          expect(body.containsKey('email'), false);
          expect(body.containsKey('p_sector'), false);
          devices.add(body['p_device']);
          claims++;
          if (claims == 1) throw const CloudException('Resposta perdida');
          return http.Response(
            '{"activated":true,"slot":"cozinha","duplicate":true}',
            200,
          );
        }
        return http.Response(
          '[{"role":"operator","sector":"cozinha","features_version":7}]',
          200,
        );
      });
      final cloud = CloudService(db, client: client);
      try {
        await cloud.configure(
          'https://example.supabase.co',
          'public',
          '11111111-1111-4111-8111-111111111111',
        );
        await expectLater(
          cloud.activateDevice('A'.padRight(32, 'A')),
          throwsA(isA<CloudException>()),
        );
        expect(await db.setting('access_verified'), isNull);
        await cloud.activateDevice('A'.padRight(32, 'A'));
        expect(signups, 1);
        expect(devices.toSet().length, 1);
        expect(await db.setting('sector'), 'cozinha');
        expect(await db.setting('device_mode'), '1');
        await expectLater(cloud.logout(), throwsA(isA<CloudException>()));
      } finally {
        await db.close();
        client.close();
      }
    },
  );
  test(
    'Credencial perdida em banco vinculado não cria outra identidade',
    () async {
      final db = LocalDatabase(NativeDatabase.memory());
      final client = MockClient(
        (_) async => throw StateError('Não deve chamar a rede'),
      );
      try {
        await db.setSetting('binding', 'vinculo');
        await expectLater(
          CloudService(
            db,
            client: client,
          ).activateDevice('A'.padRight(32, 'A')),
          throwsA(isA<CloudException>()),
        );
      } finally {
        await db.close();
        client.close();
      }
    },
  );
  testWidgets(
    'Aparelho de setor abre lançamento offline sem login ou responsável',
    (tester) async {
      final db = LocalDatabase(NativeDatabase.memory());
      final state = AppState(db);
      addTearDown(() async {
        state.dispose();
        await db.close();
      });
      await db.setSetting('role', 'operator');
      await db.setSetting('sector', 'cozinha');
      await db.setSetting('access_verified', '1');
      await db.setSetting('device_mode', '1');
      await db.setSetting('auto_backup', 'false');
      await state.load();
      await tester.pumpWidget(ConsumptionApp(state: state));
      await tester.pumpAndSettle();
      expect(find.text('Novo lançamento'), findsOneWidget);
      expect(find.text('Cozinha'), findsWidgets);
      expect(find.text('E-mail'), findsNothing);
      expect(find.text('Responsável *'), findsNothing);
      expect(find.text('Administração'), findsNothing);
      expect(
        tester
            .widget<NavigationBar>(find.byType(NavigationBar))
            .destinations
            .length,
        2,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Administração abre sem senha e limpa credenciais locais antigas',
    (tester) async {
      final db = LocalDatabase(NativeDatabase.memory());
      final state = AppState(db);
      addTearDown(() async {
        state.dispose();
        await db.close();
      });
      await db.setSetting('role', 'admin');
      await db.setSetting('access_verified', '1');
      const binding = 'loja|admin';
      await db.setSetting('binding', binding);
      await db.setSetting('admin_password_required', '1');
      await db.setSetting('auto_backup', 'false');
      final passwordKey = 'admin_guard_${sha256.convert(utf8.encode(binding))}';
      const secureStorage = FlutterSecureStorage();
      await secureStorage.write(key: passwordKey, value: 'legacy-hash');
      await secureStorage.write(
        key: '${passwordKey}_lock',
        value: '{"failures":5}',
      );
      await state.load();
      expect(state.canManage, true);
      expect(state.accessReady, true);
      expect(await secureStorage.read(key: passwordKey), isNull);
      expect(await secureStorage.read(key: '${passwordKey}_lock'), isNull);
      expect(await db.setting('admin_password_required'), isNull);
      await tester.pumpWidget(ConsumptionApp(state: state));
      await tester.pumpAndSettle();
      expect(find.text('Definir senha'), findsNothing);
      expect(find.text('Acesso administrativo'), findsNothing);
      expect(find.text('E-mail'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
