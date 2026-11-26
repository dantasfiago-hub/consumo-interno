import 'dart:async';

import 'package:consumo_interno/app/app_state.dart';
import 'package:consumo_interno/core/theme/app_theme.dart';
import 'package:consumo_interno/domain/models.dart';
import 'package:consumo_interno/features/consumption/presentation/consumption_query_builder.dart';
import 'package:consumo_interno/features/consumption/presentation/history_page.dart';
import 'package:consumo_interno/infrastructure/local/database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<AppState> createState(WidgetTester tester) async {
    final db = LocalDatabase(NativeDatabase.memory());
    final state = AppState(db);
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() async {
      state.dispose();
      await db.close();
      await tester.binding.setSurfaceSize(null);
    });
    await db.setSetting('role', 'admin');
    await db.setSetting('access_verified', '1');
    await state.load();
    return state;
  }

  Widget page(AppState state, ConsumptionPageLoader loader) => MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: HistoryPage(state: state, loader: loader),
    ),
  );

  Consumption record() => Consumption(
    id: 'consumption-1',
    date: '2026-11-26',
    createdAt: '2026-11-26T12:00:00Z',
    operatorName: 'Ana',
    sector: 'cozinha',
    note: '',
    items: [
      ConsumptionItem(
        id: 'item-1',
        productId: 'product-1',
        code: '0001',
        description: 'Arroz',
        unit: 'UN',
        amount: 1000,
        totalCents: 0,
      ),
    ],
  );

  testWidgets('primeira consulta mostra carregamento, não lista vazia', (
    tester,
  ) async {
    final state = await createState(tester);
    final result = Completer<List<Consumption>>();
    await tester.pumpWidget(
      page(state, ({sectorId, search, limit, offset = 0}) => result.future),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Nenhum lançamento'), findsNothing);
    expect(find.text('Nenhum resultado para a busca'), findsNothing);

    result.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('Nenhum lançamento'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('erro inicial oferece retry sem sugerir lista vazia', (
    tester,
  ) async {
    final state = await createState(tester);
    var calls = 0;
    Future<List<Consumption>> loader({
      String? sectorId,
      String? search,
      int? limit,
      int offset = 0,
    }) async {
      calls++;
      if (calls == 1) throw StateError('Falha simulada');
      return [record()];
    }

    await tester.pumpWidget(page(state, loader));
    await tester.pumpAndSettle();
    expect(
      find.text('Não foi possível consultar os consumos.'),
      findsOneWidget,
    );
    expect(find.text('Falha simulada'), findsOneWidget);
    expect(find.text('Nenhum lançamento'), findsNothing);
    expect(find.text('Tentar novamente'), findsOneWidget);

    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ana'), findsOneWidget);
    expect(calls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('lista vazia distingue ausência de resultados da busca', (
    tester,
  ) async {
    final state = await createState(tester);
    await tester.pumpWidget(
      page(state, ({sectorId, search, limit, offset = 0}) async => []),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nenhum lançamento'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'sem correspondência');
    await tester.pumpAndSettle();
    expect(find.text('Nenhum resultado para a busca'), findsOneWidget);
    expect(find.text('Nenhum lançamento'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('lista permanece visível quando uma recarga falha', (
    tester,
  ) async {
    final state = await createState(tester);
    var calls = 0;
    Future<List<Consumption>> loader({
      String? sectorId,
      String? search,
      int? limit,
      int offset = 0,
    }) async {
      calls++;
      if (calls == 1) return List.generate(51, (_) => record());
      throw StateError('Falha de atualização');
    }

    await tester.pumpWidget(page(state, loader));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ana'), findsWidgets);

    await tester.scrollUntilVisible(
      find.text('Carregar mais'),
      600,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
      maxScrolls: 30,
    );
    await tester.tap(find.text('Carregar mais'));
    await tester.pumpAndSettle();
    expect(
      find.text('Não foi possível atualizar o histórico: Falha de atualização'),
      findsOneWidget,
    );
    expect(find.textContaining('Ana'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('busca aplica debounce e descarta resultado que chega atrasado', (
    tester,
  ) async {
    final state = await createState(tester);
    final requests = <String, Completer<List<Consumption>>>{};
    Future<List<Consumption>> loader({
      String? sectorId,
      String? search,
      int? limit,
      int offset = 0,
    }) {
      final request = Completer<List<Consumption>>();
      requests[search ?? ''] = request;
      return request.future;
    }

    await tester.pumpWidget(page(state, loader));
    requests['']!.complete([]);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'antigo');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    expect(requests.containsKey('antigo'), isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests.containsKey('antigo'), isTrue);

    await tester.enterText(find.byType(TextField), 'novo');
    await tester.pump(const Duration(milliseconds: 300));
    expect(requests.containsKey('novo'), isTrue);
    requests['novo']!.complete([record()]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ana'), findsOneWidget);

    requests['antigo']!.complete([]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ana'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
