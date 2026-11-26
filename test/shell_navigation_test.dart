import 'package:consumo_interno/app/app_state.dart';
import 'package:consumo_interno/app/shell.dart';
import 'package:consumo_interno/infrastructure/local/database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppState> _stateFor(String role) async {
  final state = AppState(LocalDatabase(NativeDatabase.memory()));
  await state.db.setSetting('role', role);
  await state.db.setSetting('access_verified', '1');
  if (role == 'operator') {
    await state.db.setSetting('sector', 'cozinha');
  }
  await state.load();
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final role in ['admin', 'operator']) {
    for (final width in [360.0, 390.0, 1280.0]) {
      testWidgets('Navegação $role em ${width.toInt()} pixels', (tester) async {
        final state = await _stateFor(role);
        final size = Size(width, 900);
        await tester.binding.setSurfaceSize(size);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() async {
          state.dispose();
          await state.db.close();
          await tester.binding.setSurfaceSize(null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(MaterialApp(home: Shell(state: state)));
        await tester.pumpAndSettle();

        if (width < 900) {
          final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
          expect(
            bar.labelBehavior,
            NavigationDestinationLabelBehavior.alwaysShow,
          );
          final destinations = tester.widgetList<NavigationDestination>(
            find.byType(NavigationDestination),
          );
          expect(
            destinations.map((destination) => destination.label),
            role == 'admin'
                ? ['Lançar', 'Histórico', 'Relatórios', 'Produtos', 'Mais']
                : ['Lançar', 'Cancelar'],
          );
          if (role == 'admin') {
            expect(destinations.last.tooltip, 'Mais opções');
            await tester.tap(find.text('Mais'));
            await tester.pumpAndSettle();
            expect(find.text('Exportações'), findsOneWidget);
            expect(find.text('Configurações'), findsOneWidget);
            expect(find.text('Administração'), findsOneWidget);
            await tester.tap(
              find.widgetWithText(ListTile, 'Administração').first,
            );
            await tester.pumpAndSettle();

            await tester.tap(find.text('Mais'));
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<NavigationBar>(find.byType(NavigationBar))
                  .selectedIndex,
              4,
            );
            final selectedAdministration = tester.widget<ListTile>(
              find.widgetWithText(ListTile, 'Administração'),
            );
            expect(selectedAdministration.selected, isTrue);
            await tester.tap(
              find.widgetWithText(ListTile, 'Administração').first,
            );
            await tester.pumpAndSettle();
          } else {
            await tester.tap(find.text('Cancelar'));
            await tester.pumpAndSettle();
            expect(find.text('Consumos e cancelamento'), findsOneWidget);
          }
        } else {
          expect(find.byType(NavigationBar), findsNothing);
          if (role == 'admin') {
            for (final label in [
              'Produtos',
              'Lançar consumo',
              'Histórico',
              'Relatórios',
              'Exportações',
              'Configurações',
              'Administração',
            ]) {
              expect(find.widgetWithText(ListTile, label), findsOneWidget);
            }
          } else {
            expect(
              find.widgetWithText(ListTile, 'Lançar consumo'),
              findsOneWidget,
            );
            expect(
              find.widgetWithText(ListTile, 'Cancelar consumo'),
              findsOneWidget,
            );
          }
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
