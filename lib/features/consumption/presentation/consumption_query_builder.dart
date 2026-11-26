import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../domain/models.dart';

typedef ConsumptionPageLoader =
    Future<List<Consumption>> Function({
      String? sectorId,
      int? limit,
      int offset,
    });

/// Keeps full report reads out of the application's periodic state reload.
class ConsumptionQueryBuilder extends StatefulWidget {
  final AppState state;
  final bool active;
  final int? limit;
  final String? sectorId;
  final Object? cacheKey;
  final Object? reloadKey;
  final ConsumptionPageLoader? loader;
  final Widget Function(
    BuildContext context,
    List<Consumption> records,
    bool loading,
    Object? error,
  )
  builder;

  const ConsumptionQueryBuilder({
    super.key,
    required this.state,
    required this.builder,
    this.active = true,
    this.limit,
    this.sectorId,
    this.cacheKey,
    this.reloadKey,
    this.loader,
  });

  @override
  State<ConsumptionQueryBuilder> createState() =>
      _ConsumptionQueryBuilderState();
}

class _ConsumptionQueryBuilderState extends State<ConsumptionQueryBuilder> {
  Object? _queryKey;
  Object? _recordsKey;
  Future<List<Consumption>>? _query;
  List<Consumption> _records = [];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.state,
    builder: (context, _) {
      final state = widget.state;
      final active = widget.active && state.accessReady;
      final key = (
        state,
        state.dataRevision,
        state.role,
        state.sectorId,
        active,
        widget.limit,
        widget.sectorId,
        widget.reloadKey,
      );
      if (_queryKey != key) {
        _queryKey = key;
        _query = active
            ? (widget.loader ?? state.consumption.load)(
                limit: widget.limit,
                sectorId: widget.sectorId,
                offset: 0,
              )
            : null;
      }
      final recordsKey = (
        state,
        state.role,
        state.sectorId,
        active,
        widget.sectorId,
        widget.cacheKey,
      );
      return FutureBuilder<List<Consumption>>(
        future: _query,
        builder: (context, snapshot) {
          final ready =
              active && snapshot.connectionState == ConnectionState.done;
          if (ready && snapshot.hasData) {
            _records = snapshot.data!;
            _recordsKey = recordsKey;
          }
          final records = _recordsKey == recordsKey ? _records : <Consumption>[];
          return widget.builder(
            context,
            records,
            active && !ready,
            ready ? snapshot.error : null,
          );
        },
      );
    },
  );
}
