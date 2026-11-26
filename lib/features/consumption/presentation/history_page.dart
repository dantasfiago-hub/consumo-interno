import 'dart:async';

import 'consumption_query_builder.dart';
import 'package:flutter/material.dart';
import '../../../core/access/sectors.dart';
import '../../../app/app_state.dart';
import '../../../domain/models.dart';
import '../../../core/widgets/common.dart';

class HistoryPage extends StatefulWidget {
  final AppState state;
  final bool active;
  final ConsumptionPageLoader? loader;
  const HistoryPage({
    super.key,
    required this.state,
    this.active = true,
    this.loader,
  });
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String query = '', committedQuery = '';
  bool debouncing = false;
  Timer? _searchTimer;

  @override
  void dispose() {
    _searchTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConsumptionQueryBuilder(
    state: widget.state,
    active: widget.active,
    search: committedQuery,
    cacheKey: committedQuery,
    paginated: true,
    pageSize: 50,
    loader: widget.loader,
    builder:
        (
          context,
          records,
          loading,
          error, {
          required hasMore,
          required loadMore,
          required retry,
        }) => _buildContent(
          context,
          records,
          loading,
          error,
          hasMore: hasMore,
          loadMore: loadMore,
          retry: retry,
        ),
  );

  Widget _buildContent(
    BuildContext context,
    List<Consumption> source,
    bool loading,
    Object? loadError, {
    required bool hasMore,
    required VoidCallback loadMore,
    required VoidCallback retry,
  }) {
    final visibleLoading = loading || debouncing;
    final visibleError = debouncing ? null : loadError;
    final records = source;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PageTitle(
            'Consumos e cancelamento',
            'Confira os lançamentos e acompanhe o envio.',
          ),
          TextField(
            onChanged: _searchChanged,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Buscar data, responsável, setor ou produto',
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: visibleLoading ? 4 : 0,
            child: visibleLoading ? const LinearProgressIndicator() : null,
          ),
          if (visibleError != null && records.isNotEmpty)
            MaterialBanner(
              content: Text(
                'Não foi possível atualizar o histórico: ${friendlyError(visibleError)}',
              ),
              leading: const Icon(Icons.warning_amber_outlined),
              actions: [
                TextButton(
                  onPressed: retry,
                  child: const Text('Tentar novamente'),
                ),
              ],
            ),
          Expanded(
            child: records.isEmpty
                ? _emptyOrStatus(visibleError, visibleLoading, retry)
                : ListView.builder(
                    itemCount: records.length + (hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == records.length) {
                        return TextButton(
                          onPressed: visibleLoading ? null : loadMore,
                          child: const Text('Carregar mais'),
                        );
                      }
                      final c = records[index];
                      final pending = widget.state.pending.any(
                        (op) => op['entity_id'] == c.id,
                      );
                      return Card(
                        child: ExpansionTile(
                          leading: Icon(
                            c.status == 'cancelled'
                                ? Icons.cancel_outlined
                                : Icons.receipt_long_outlined,
                          ),
                          title: Text(
                            '${c.date.split('-').reversed.join('/')}${c.totalCents > 0 ? ' · ${money(c.totalCents)}' : ''}',
                          ),
                          subtitle: Text(
                            '${c.operatorName}${c.sector.isEmpty ? '' : ' · ${sectorLabel(c.assignedSector ?? c.sector)}'}\n${c.status == 'cancelled' ? 'Cancelado · ' : ''}${pending ? 'Envio pendente' : 'Sincronizado'}',
                          ),
                          children: [
                            for (final i in c.items)
                              ListTile(
                                title: Text('${i.code} · ${i.description}'),
                                subtitle: Text(
                                  '${quantity(i.amount, i.unit)} ${i.unit}',
                                ),
                                trailing: i.totalCents > 0
                                    ? Text(money(i.totalCents))
                                    : null,
                              ),
                            if (c.note.isNotEmpty)
                              ListTile(
                                title: Text('Observação'),
                                subtitle: Text(c.note),
                              ),
                            if (c.cancellationReason != null)
                              ListTile(
                                title: Text('Motivo do cancelamento'),
                                subtitle: Text(c.cancellationReason!),
                              ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: SelectableText(
                                'ID: ${c.id}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (widget.state.canManage &&
                                c.sectorId == null &&
                                !c.exportLocked)
                              TextButton(
                                onPressed: () => _classify(context, c),
                                child: const Text(
                                  'Definir setor do consumo antigo',
                                ),
                              ),
                            if (c.exportLocked)
                              const ListTile(
                                title: Text(
                                  'Consumo protegido por exportação. Procure o administrador para correções.',
                                ),
                              ),
                            if (widget.state.canCancel(c))
                              TextButton.icon(
                                icon: Icon(Icons.block),
                                label: Text('Cancelar lançamento'),
                                onPressed: () async {
                                  final reason = await reasonDialog(context);
                                  if (reason != null && context.mounted) {
                                    await guarded(
                                      context,
                                      () => widget.state.cancel(c, reason),
                                    );
                                  }
                                },
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _searchChanged(String value) {
    _searchTimer?.cancel();
    setState(() {
      query = value;
      debouncing = true;
    });
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        committedQuery = query;
        debouncing = false;
      });
    });
  }

  Widget _emptyOrStatus(Object? error, bool loading, VoidCallback retry) {
    if (loading) {
      return const Center(
        child: CircularProgressIndicator(
          semanticsLabel: 'Carregando histórico de consumos',
        ),
      );
    }
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 40),
              const SizedBox(height: 12),
              Text(
                'Não foi possível consultar os consumos.',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(friendlyError(error), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: retry,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }
    return EmptyState(
      committedQuery.isEmpty
          ? 'Nenhum lançamento'
          : 'Nenhum resultado para a busca',
      committedQuery.isEmpty
          ? 'Os consumos registrados aparecerão aqui.'
          : 'Tente outro termo de busca.',
    );
  }

  Future<void> _classify(BuildContext context, Consumption c) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Setor do consumo antigo'),
        children: sectors.entries
            .map(
              (e) => SimpleDialogOption(
                onPressed: () => Navigator.pop(context, e.key),
                child: Text(e.value),
              ),
            )
            .toList(),
      ),
    );
    if (selected == null || !context.mounted) return;
    final reason = await reasonDialog(context);
    if (reason != null && context.mounted) {
      await guarded(
        context,
        () => widget.state.assignLegacySector(c.id, selected, reason),
      );
    }
  }
}
