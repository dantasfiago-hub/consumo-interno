import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_state.dart';
import '../../../domain/models.dart';

typedef ConsumptionPageLoader =
    Future<List<Consumption>> Function({
      String? sectorId,
      String? search,
      int? limit,
      int offset,
    });

typedef ConsumptionQueryViewBuilder =
    Widget Function(
      BuildContext context,
      List<Consumption> records,
      bool loading,
      Object? error, {
      required bool hasMore,
      required VoidCallback loadMore,
      required VoidCallback retry,
    });

/// Keeps full report reads out of the application's periodic state reload.
class ConsumptionQueryBuilder extends StatefulWidget {
  final AppState state;
  final bool active;
  final int? limit;
  final int pageSize;
  final bool paginated;
  final String? search;
  final String? sectorId;
  final Object? cacheKey;
  final Object? reloadKey;
  final ConsumptionPageLoader? loader;
  final ConsumptionQueryViewBuilder builder;

  const ConsumptionQueryBuilder({
    super.key,
    required this.state,
    required this.builder,
    this.active = true,
    this.limit,
    this.pageSize = 50,
    this.paginated = false,
    this.search,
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
  Object? _queryIdentity;
  Object? _recordsKey;
  List<Consumption> _records = [];
  bool _loading = false, _hasMore = false, _failedAppend = false;
  Object? _error;
  int _requestGeneration = 0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.state,
    builder: (context, _) {
      final state = widget.state;
      final active = widget.active && state.accessReady;
      final identity = (
        state,
        state.role,
        state.sectorId,
        active,
        widget.search,
        widget.sectorId,
        widget.cacheKey,
        widget.paginated,
        widget.pageSize,
        widget.limit,
      );
      final key = (identity, state.dataRevision, widget.reloadKey);
      if (_queryKey != key) {
        _queryKey = key;
        _queryIdentity = identity;
        if (_recordsKey != identity) {
          _hasMore = false;
        }
        if (active) {
          _startQuery(identity, append: false);
        } else {
          _requestGeneration++;
          _loading = false;
          _error = null;
          _hasMore = false;
        }
      }
      final records = _recordsKey == identity ? _records : <Consumption>[];
      return widget.builder(
        context,
        records,
        _loading,
        _error,
        hasMore: _hasMore,
        loadMore: _loadMore,
        retry: _retry,
      );
    },
  );

  void _startQuery(Object identity, {required bool append}) {
    final generation = ++_requestGeneration;
    final pageSize = widget.pageSize;
    final limit = widget.paginated ? pageSize + 1 : widget.limit;
    final offset = append ? _records.length : 0;
    _loading = true;
    _error = null;
    _failedAppend = append;
    unawaited(
      _runQuery(
        identity,
        generation: generation,
        append: append,
        pageSize: pageSize,
        limit: limit,
        offset: offset,
      ),
    );
  }

  Future<void> _runQuery(
    Object identity, {
    required int generation,
    required bool append,
    required int pageSize,
    required int? limit,
    required int offset,
  }) async {
    try {
      final loader = widget.loader ?? widget.state.consumption.load;
      final result = await loader(
        search: widget.search,
        sectorId: widget.sectorId,
        limit: limit,
        offset: offset,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        final page = widget.paginated ? result.take(pageSize).toList() : result;
        _records = append ? [..._records, ...page] : page;
        _recordsKey = identity;
        _hasMore = widget.paginated && result.length > pageSize;
        _loading = false;
        _error = null;
        _failedAppend = false;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _loadMore() {
    final identity = _queryIdentity;
    if (_loading || !_hasMore || !widget.paginated || identity == null) {
      return;
    }
    setState(() => _startQuery(identity, append: true));
  }

  void _retry() {
    final identity = _queryIdentity;
    if (_loading || identity == null) return;
    setState(() => _startQuery(identity, append: _failedAppend));
  }
}
