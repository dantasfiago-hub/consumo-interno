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
  String query = '';
  int visibleCount = 50;
  int reloadGeneration = 0;
  @override
  Widget build(BuildContext context) => ConsumptionQueryBuilder(
    state: widget.state,
    active: widget.active,
    limit: query.isEmpty ? visibleCount + 1 : null,
    cacheKey: query,
    reloadKey: reloadGeneration,
    loader: widget.loader,
    builder: (context, records, loading, error) =>
        _buildContent(context, records, loading, error),
  );

  Widget _buildContent(
    BuildContext context,
    List<Consumption> source,
    bool loading,
    Object? loadError,
  ) {
    final matches = source
        .where(
          (c) =>
              '${c.date} ${c.operatorName} ${sectorLabel(c.assignedSector ?? c.sector)} ${c.items.map((i) => i.description).join(' ')}'
                  .toLowerCase()
                  .contains(query.toLowerCase()),
        )
        .take(visibleCount + 1)
        .toList();
    final hasMore = matches.length > visibleCount;
    final records = matches.take(visibleCount).toList();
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
            onChanged: (v) => setState(() {
              query = v;
              visibleCount = 50;
            }),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Buscar data, responsável, setor ou produto',
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: loading ? 4 : 0,
            child: loading ? const LinearProgressIndicator() : null,
          ),
          if (loadError != null && records.isNotEmpty)
            MaterialBanner(
              content: Text(
                'Não foi possível atualizar o histórico: ${friendlyError(loadError)}',
              ),
              leading: const Icon(Icons.warning_amber_outlined),
              actions: [
                TextButton(
                  onPressed: _retry,
                  child: const Text('Tentar novamente'),
                ),
              ],
            ),
          Expanded(
            child: records.isEmpty
                ? _emptyOrStatus(loadError, loading)
                : ListView.builder(
                    itemCount: records.length + (hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == records.length) {
                        return TextButton(
                          onPressed: () => setState(() => visibleCount += 50),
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

  Widget _emptyOrStatus(Object? error, bool loading) {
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
                onPressed: _retry,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }
    return EmptyState(
      query.isEmpty ? 'Nenhum lançamento' : 'Nenhum resultado para a busca',
      query.isEmpty
          ? 'Os consumos registrados aparecerão aqui.'
          : 'Tente outro termo de busca.',
    );
  }

  void _retry() => setState(() => reloadGeneration++);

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
