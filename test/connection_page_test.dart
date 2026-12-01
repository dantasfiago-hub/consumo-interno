import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:consumo_interno/app/app_state.dart';
import 'package:consumo_interno/app/connection_page.dart';
import 'package:consumo_interno/core/activation/activation_config.dart';
import 'package:consumo_interno/infrastructure/local/database.dart';

void main() {
  const embedded = ConnectionConfig(
    'https://example.supabase.co',
    'sb_publishable_public',
    '11111111-1111-4111-8111-111111111111',
  );

  testWidgets('Conexão incorporada deixa apenas a ativação na tela', (
    tester,
  ) async {
    final db = LocalDatabase(NativeDatabase.memory());
    final state = AppState(db);
    addTearDown(() async {
      state.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: ConnectionPage(state: state, embeddedConnection: embedded),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('URL do projeto'), findsNothing);
    expect(find.text('Chave pública'), findsNothing);
    expect(find.text('ID da loja (UUID)'), findsNothing);
    expect(find.byKey(const Key('activation-code')), findsOneWidget);
    expect(find.text('Colar código/QR'), findsOneWidget);
  });

  testWidgets('Configuração manual fica recolhida em Avançado', (tester) async {
    final db = LocalDatabase(NativeDatabase.memory());
    final state = AppState(db);
    addTearDown(() async {
      state.dispose();
      await db.close();
    });

    await tester.pumpWidget(MaterialApp(home: ConnectionPage(state: state)));
    await tester.pumpAndSettle();

    expect(find.text('URL do projeto'), findsNothing);
    await tester.tap(find.text('Avançado — configuração manual'));
    await tester.pumpAndSettle();
    expect(find.text('URL do projeto'), findsOneWidget);
    expect(find.text('Chave pública'), findsOneWidget);
    expect(find.text('ID da loja (UUID)'), findsOneWidget);
  });
}
