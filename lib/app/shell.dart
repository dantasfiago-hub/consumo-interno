import 'package:flutter/material.dart';

import '../features/administration/presentation/administration_page.dart';
import 'app_state.dart';
import '../features/settings/presentation/appearance_card.dart';
import 'connection_page.dart';
import 'admin_unlock_page.dart';
import '../core/access/sectors.dart';
import '../features/exports/presentation/exports_page.dart';
import '../features/products/presentation/products_page.dart';
import '../features/consumption/presentation/entry_page.dart';
import '../features/consumption/presentation/history_page.dart';
import '../features/reports/presentation/reports_page.dart';
import '../features/settings/presentation/settings_page.dart';

enum _ShellDestination {
  products,
  entry,
  history,
  reports,
  exports,
  settings,
  administration,
}

typedef _ShellPageBuilder = Widget Function(AppState state, bool active);

Widget _productsPage(AppState state, bool _) => ProductsPage(state: state);
Widget _entryPage(AppState state, bool _) => EntryPage(state: state);
Widget _historyPage(AppState state, bool active) =>
    HistoryPage(state: state, active: active);
Widget _reportsPage(AppState state, bool active) =>
    ReportsPage(state: state, active: active);
Widget _exportsPage(AppState state, bool active) =>
    ExportsPage(state: state, active: active);
Widget _settingsPage(AppState state, bool _) => SettingsPage(state: state);
Widget _administrationPage(AppState state, bool _) =>
    AdministrationPage(state: state);

class _ShellDestinationSpec {
  final _ShellDestination destination;
  final String label;
  final String compactLabel;
  final IconData icon;
  final _ShellPageBuilder page;

  const _ShellDestinationSpec({
    required this.destination,
    required this.label,
    required this.compactLabel,
    required this.icon,
    required this.page,
  });
}

class Shell extends StatefulWidget {
  final AppState state;
  const Shell({super.key, required this.state});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  _ShellDestination selected = _ShellDestination.products;
  static const adminDestinations = [
    _ShellDestinationSpec(
      destination: _ShellDestination.products,
      label: 'Produtos',
      compactLabel: 'Produtos',
      icon: Icons.inventory_2_outlined,
      page: _productsPage,
    ),
    _ShellDestinationSpec(
      destination: _ShellDestination.entry,
      label: 'Lançar consumo',
      compactLabel: 'Lançar',
      icon: Icons.add_circle_outline,
      page: _entryPage,
    ),
    _ShellDestinationSpec(
      destination: _ShellDestination.history,
      label: 'Histórico',
      compactLabel: 'Histórico',
      icon: Icons.receipt_long_outlined,
      page: _historyPage,
    ),
    _ShellDestinationSpec(
      destination: _ShellDestination.reports,
      label: 'Relatórios',
      compactLabel: 'Relatórios',
      icon: Icons.bar_chart_outlined,
      page: _reportsPage,
    ),
    _ShellDestinationSpec(
      destination: _ShellDestination.exports,
      label: 'Exportações',
      compactLabel: 'Exportar',
      icon: Icons.file_upload_outlined,
      page: _exportsPage,
    ),
    _ShellDestinationSpec(
      destination: _ShellDestination.settings,
      label: 'Configurações',
      compactLabel: 'Ajustes',
      icon: Icons.settings_outlined,
      page: _settingsPage,
    ),
    _ShellDestinationSpec(
      destination: _ShellDestination.administration,
      label: 'Administração',
      compactLabel: 'Admin',
      icon: Icons.admin_panel_settings_outlined,
      page: _administrationPage,
    ),
  ];
  static const sectorDestinations = [
    _ShellDestinationSpec(
      destination: _ShellDestination.entry,
      label: 'Lançar consumo',
      compactLabel: 'Lançar',
      icon: Icons.add_circle_outline,
      page: _entryPage,
    ),
    _ShellDestinationSpec(
      destination: _ShellDestination.history,
      label: 'Cancelar consumo',
      compactLabel: 'Cancelar',
      icon: Icons.cancel_outlined,
      page: _historyPage,
    ),
  ];
  static const compactAdminDestinations = [
    _ShellDestination.entry,
    _ShellDestination.history,
    _ShellDestination.reports,
    _ShellDestination.products,
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && widget.state.adminProtected) {
      widget.state.lockAdministration();
    }
    if (state == AppLifecycleState.resumed) widget.state.sync();
  }

  Future<void> leave() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair ou trocar de setor?'),
        content: const Text(
          'Os registros serão sincronizados e uma cópia local será preservada. Rascunhos ainda não lançados serão descartados. Para entrar novamente ou trocar de setor, use um código autorizado pelo administrador.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sincronizar e sair'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await widget.state.leaveForSetup();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.state,
    builder: (context, _) {
      final s = widget.state;
      if (!s.session.accessReady) return ConnectionPage(state: s);
      if (s.adminProtected && !s.adminGuard.unlocked) {
        return AdminUnlockPage(state: s);
      }
      final destinations = s.canManage ? adminDestinations : sectorDestinations;
      if (!destinations.any((item) => item.destination == selected)) {
        selected = destinations.first.destination;
      }
      final selectedIndex = destinations.indexWhere(
        (item) => item.destination == selected,
      );
      final wide = MediaQuery.sizeOf(context).width >= 900;
      final compactDestinations = s.canManage
          ? compactAdminDestinations
                .map(
                  (destination) => adminDestinations.firstWhere(
                    (item) => item.destination == destination,
                  ),
                )
                .toList()
          : sectorDestinations;
      final moreDestinations = s.canManage
          ? adminDestinations
                .where(
                  (item) =>
                      !compactAdminDestinations.contains(item.destination),
                )
                .toList()
          : const <_ShellDestinationSpec>[];
      final compactSelectedIndex = compactDestinations.indexWhere(
        (item) => item.destination == selected,
      );
      return Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              Image.asset(
                'assets/branding/app_icon.png',
                width: 32,
                height: 32,
                semanticLabel: 'Consumo interno',
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.canManage ? 'Consumo interno' : sectorLabel(s.sectorId),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              key: const ValueKey('change-theme'),
              tooltip: 'Alterar tema',
              icon: const Icon(Icons.brightness_6_outlined),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Tema do aparelho'),
                  content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: AppearanceCard(controller: s.appearance),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Fechar'),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Sair ou trocar de setor',
              onPressed: s.syncing ? null : leave,
              icon: const Icon(Icons.logout),
            ),
            if (s.adminProtected)
              IconButton(
                tooltip: 'Bloquear administração',
                onPressed: s.lockAdministration,
                icon: const Icon(Icons.lock_outline),
              ),
            if (wide)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Chip(
                  avatar: Icon(
                    s.pending.isEmpty
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_upload_outlined,
                    size: 18,
                  ),
                  label: Text(
                    s.cloudConfigured
                        ? '${s.pending.length} pendências'
                        : 'Modo local',
                  ),
                ),
              ),
            IconButton(
              tooltip: 'Sincronizar',
              onPressed: s.syncing || !s.cloudConfigured
                  ? null
                  : () => s.sync(),
              icon: s.syncing
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.sync),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: Column(
          children: [
            if (!wide)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: Row(
                  children: [
                    Icon(
                      s.cloudConfigured
                          ? Icons.cloud_upload_outlined
                          : Icons.cloud_off_outlined,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.syncing
                            ? 'Sincronizando...'
                            : '${s.cloudConfigured ? 'Dados locais' : 'Modo local'} · ${s.pending.length} pendência(s)',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (s.syncError.isNotEmpty)
              MaterialBanner(
                content: Text(
                  s.syncError,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                leading: Icon(Icons.cloud_off),
                actions: [
                  TextButton(
                    onPressed: s.canManage
                        ? () => setState(
                            () => selected = _ShellDestination.settings,
                          )
                        : () => s.sync(),
                    child: Text(
                      s.canManage ? 'Ver pendências' : 'Tentar sincronizar',
                    ),
                  ),
                ],
              ),
            Expanded(
              child: Row(
                children: [
                  if (wide)
                    SizedBox(
                      width: 224,
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: Column(
                          children: [
                            const SizedBox(height: 20),
                            for (final item in destinations)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  selected: selected == item.destination,
                                  selectedTileColor: Theme.of(
                                    context,
                                  ).colorScheme.primaryContainer,
                                  leading: Icon(item.icon),
                                  title: Text(item.label),
                                  onTap: () => setState(
                                    () => selected = item.destination,
                                  ),
                                ),
                              ),
                            const Spacer(),
                            Padding(
                              padding: EdgeInsets.all(20),
                              child: Text(
                                'Uso interno\nAndroid e Windows',
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: IndexedStack(
                      index: selectedIndex,
                      children: [
                        for (final item in destinations)
                          item.page(s, selected == item.destination),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                selectedIndex: compactSelectedIndex < 0
                    ? compactDestinations.length
                    : compactSelectedIndex,
                onDestinationSelected: (index) {
                  if (index == compactDestinations.length) {
                    _showMore(context, moreDestinations);
                  } else {
                    setState(
                      () => selected = compactDestinations[index].destination,
                    );
                  }
                },
                destinations: [
                  for (final item in compactDestinations)
                    NavigationDestination(
                      icon: Icon(item.icon),
                      label: item.compactLabel,
                      tooltip: item.label,
                    ),
                  if (s.canManage)
                    const NavigationDestination(
                      icon: Icon(Icons.more_horiz),
                      label: 'Mais',
                      tooltip: 'Mais opções',
                    ),
                ],
              ),
      );
    },
  );

  Future<void> _showMore(
    BuildContext context,
    List<_ShellDestinationSpec> destinations,
  ) async {
    final destination = await showModalBottomSheet<_ShellDestination>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Mais opções',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            for (final item in destinations)
              Tooltip(
                message: item.label,
                child: ListTile(
                  selected: selected == item.destination,
                  leading: Icon(item.icon),
                  title: Text(item.label),
                  onTap: () => Navigator.pop(context, item.destination),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (destination != null && mounted) {
      setState(() => selected = destination);
    }
  }
}
