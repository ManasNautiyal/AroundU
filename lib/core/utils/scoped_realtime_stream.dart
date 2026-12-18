import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Describes a server-filtered Supabase Postgres Changes subscription target.
class RealtimeFilterSpec {
  final String table;
  final PostgresChangeFilter? filter;

  const RealtimeFilterSpec({
    required this.table,
    this.filter,
  });
}

/// Emits periodic data using [fetch] while the app is foregrounded, pauses
/// polling in the background, and refreshes immediately on [refreshTrigger]
/// or app resume.
Stream<T> lifecyclePollingStream<T>({
  required Future<T> Function() fetch,
  required T Function() onErrorValue,
  Duration interval = const Duration(seconds: 45),
  Duration debounce = const Duration(milliseconds: 250),
  Duration resumeMinGap = const Duration(seconds: 10),
  Stream<void>? refreshTrigger,
  bool keepLastValueOnError = false,
}) {
  final controller = StreamController<T>();
  Timer? periodicTimer;
  Timer? debounceTimer;
  StreamSubscription<void>? triggerSub;
  AppLifecycleListener? lifecycleListener;
  bool isDisposed = false;
  bool isBackgrounded = false;
  bool isFetching = false;
  bool needsRefetch = false;
  bool hasEmittedValue = false;
  late T lastEmittedValue;
  DateTime? lastFetchAt;

  Future<void> fetchAndEmit() async {
    if (isDisposed) return;
    if (isFetching) {
      needsRefetch = true;
      return;
    }
    isFetching = true;
    try {
      final result = await fetch();
      lastFetchAt = DateTime.now();
      lastEmittedValue = result;
      hasEmittedValue = true;
      if (!isDisposed && !controller.isClosed) {
        controller.add(result);
      }
    } catch (_) {
      if (!isDisposed && !controller.isClosed) {
        if (keepLastValueOnError && hasEmittedValue) {
          controller.add(lastEmittedValue);
        } else {
          controller.add(onErrorValue());
        }
      }
    } finally {
      isFetching = false;
      if (needsRefetch && !isDisposed) {
        needsRefetch = false;
        unawaited(fetchAndEmit());
      }
    }
  }

  void scheduleRefresh([Duration? customDelay]) {
    if (isDisposed || isBackgrounded) return;
    debounceTimer?.cancel();
    debounceTimer = Timer(customDelay ?? debounce, fetchAndEmit);
  }

  void startPeriodicTimer() {
    periodicTimer?.cancel();
    if (isDisposed || isBackgrounded) return;
    periodicTimer = Timer.periodic(interval, (_) {
      if (!isBackgrounded) {
        unawaited(fetchAndEmit());
      }
    });
  }

  void pausePolling() {
    isBackgrounded = true;
    periodicTimer?.cancel();
    periodicTimer = null;
  }

  void resumePolling() {
    if (isDisposed) return;
    isBackgrounded = false;
    startPeriodicTimer();
    final shouldRefreshNow = lastFetchAt == null ||
        DateTime.now().difference(lastFetchAt!) >= resumeMinGap;
    if (shouldRefreshNow) {
      unawaited(fetchAndEmit());
    }
  }

  controller.onListen = () {
    unawaited(fetchAndEmit());
    startPeriodicTimer();

    if (refreshTrigger != null) {
      triggerSub = refreshTrigger.listen(
        (_) => scheduleRefresh(const Duration(milliseconds: 50)),
      );
    }

    try {
      lifecycleListener = AppLifecycleListener(
        onPause: pausePolling,
        onHide: pausePolling,
        onResume: resumePolling,
      );
    } on Object catch (_) {
      // Safe no-op in pure Dart tests where WidgetsBinding is not initialized.
    }
  };

  controller.onCancel = () {
    isDisposed = true;
    debounceTimer?.cancel();
    periodicTimer?.cancel();
    triggerSub?.cancel();
    lifecycleListener?.dispose();
    if (!controller.isClosed) {
      controller.close();
    }
  };

  return controller.stream;
}

/// Applies a single Realtime Postgres Changes event incrementally onto
/// [currentItems] so clients can avoid re-fetching full REST snapshots on
/// every `INSERT`, `UPDATE`, or `DELETE`.
({List<T> items, bool handled}) applyScopedRealtimeDelta<T>({
  required List<T> currentItems,
  required PostgresChangeEvent eventType,
  required Map<String, dynamic> newRecord,
  required Map<String, dynamic> oldRecord,
  required T? Function(Map<String, dynamic> record) itemFromRecord,
  required String Function(T item) itemId,
  int Function(T a, T b)? sortComparator,
  int? maxItems,
}) {
  final next = List<T>.from(currentItems);

  if (eventType == PostgresChangeEvent.delete) {
    final deletedId = oldRecord['id']?.toString() ?? '';
    if (deletedId.isEmpty) {
      return (items: currentItems, handled: false);
    }
    next.removeWhere((item) => itemId(item) == deletedId);
    return (items: next, handled: true);
  }

  if (eventType == PostgresChangeEvent.insert ||
      eventType == PostgresChangeEvent.update) {
    final parsed = itemFromRecord(newRecord);
    if (parsed == null) {
      final targetId =
          newRecord['id']?.toString() ?? oldRecord['id']?.toString() ?? '';
      if (targetId.isEmpty) {
        return (items: currentItems, handled: false);
      }
      next.removeWhere((item) => itemId(item) == targetId);
      return (items: next, handled: true);
    }

    final id = itemId(parsed);
    if (id.isEmpty) {
      return (items: currentItems, handled: false);
    }

    final existingIndex = next.indexWhere((item) => itemId(item) == id);
    if (existingIndex >= 0) {
      next[existingIndex] = parsed;
    } else {
      next.add(parsed);
    }

    if (sortComparator != null) {
      next.sort(sortComparator);
    }
    if (maxItems != null && next.length > maxItems) {
      return (items: next.sublist(0, maxItems), handled: true);
    }
    return (items: next, handled: true);
  }

  return (items: currentItems, handled: false);
}

/// Emits an initial filtered REST snapshot via [fetchSnapshot] and keeps it
/// updated using user-scoped Postgres Changes listeners on a single channel,
/// incremental in-memory delta patching (when [itemFromRecord] & [itemId] are
/// provided), [localChangeTrigger], and foreground resume refreshes.
Stream<List<T>> scopedRealtimeListStream<T>({
  required SupabaseClient client,
  required String channelName,
  required List<RealtimeFilterSpec> changeListeners,
  required Future<List<T>> Function() fetchSnapshot,
  T? Function(Map<String, dynamic> record)? itemFromRecord,
  String Function(T item)? itemId,
  int Function(T a, T b)? sortComparator,
  int? maxItems,
  Duration debounce = const Duration(milliseconds: 250),
  Duration resumeMinGap = const Duration(seconds: 45),
  Stream<void>? localChangeTrigger,
}) {
  final controller = StreamController<List<T>>();
  RealtimeChannel? channel;
  Timer? debounceTimer;
  StreamSubscription<void>? triggerSub;
  AppLifecycleListener? lifecycleListener;
  bool isDisposed = false;
  bool isFetching = false;
  bool needsRefetch = false;
  bool hasSnapshot = false;
  List<T> latestItems = const [];
  DateTime? lastFetchAt;

  Future<void> emitSnapshot() async {
    if (isDisposed) return;
    if (isFetching) {
      needsRefetch = true;
      return;
    }
    isFetching = true;
    try {
      final rows = await fetchSnapshot();
      latestItems = rows;
      hasSnapshot = true;
      lastFetchAt = DateTime.now();
      if (!isDisposed && !controller.isClosed) {
        controller.add(rows);
      }
    } catch (_) {
      if (!isDisposed && !controller.isClosed) {
        controller.add(hasSnapshot ? latestItems : const []);
      }
    } finally {
      isFetching = false;
      if (needsRefetch && !isDisposed) {
        needsRefetch = false;
        unawaited(emitSnapshot());
      }
    }
  }

  void scheduleRefresh([Duration? customDelay]) {
    if (isDisposed) return;
    debounceTimer?.cancel();
    debounceTimer = Timer(customDelay ?? debounce, emitSnapshot);
  }

  void handlePostgresChange(PostgresChangePayload payload) {
    if (isDisposed) return;
    if (itemFromRecord == null ||
        itemId == null ||
        !hasSnapshot ||
        isFetching) {
      scheduleRefresh();
      return;
    }

    final result = applyScopedRealtimeDelta<T>(
      currentItems: latestItems,
      eventType: payload.eventType,
      newRecord: payload.newRecord,
      oldRecord: payload.oldRecord,
      itemFromRecord: itemFromRecord,
      itemId: itemId,
      sortComparator: sortComparator,
      maxItems: maxItems,
    );
    if (result.handled) {
      latestItems = result.items;
      lastFetchAt = DateTime.now();
      if (!controller.isClosed) {
        controller.add(latestItems);
      }
    } else {
      scheduleRefresh();
    }
  }

  controller.onListen = () {
    unawaited(emitSnapshot());

    try {
      var ch = client.channel(channelName);
      for (final spec in changeListeners) {
        ch = ch.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: spec.table,
          filter: spec.filter,
          callback: handlePostgresChange,
        );
      }
      ch.subscribe();
      channel = ch;
    } catch (_) {
      // Initial REST snapshot has already been scheduled; ignore WS errors.
    }

    if (localChangeTrigger != null) {
      triggerSub = localChangeTrigger.listen(
        (_) => scheduleRefresh(const Duration(milliseconds: 50)),
      );
    }

    try {
      lifecycleListener = AppLifecycleListener(
        onResume: () {
          if (isDisposed) return;
          if (lastFetchAt == null ||
              DateTime.now().difference(lastFetchAt!) >= resumeMinGap) {
            scheduleRefresh(const Duration(milliseconds: 100));
          }
        },
      );
    } on Object catch (_) {}
  };

  controller.onCancel = () {
    isDisposed = true;
    debounceTimer?.cancel();
    triggerSub?.cancel();
    lifecycleListener?.dispose();
    final activeChannel = channel;
    channel = null;
    if (activeChannel != null) {
      try {
        unawaited(client.removeChannel(activeChannel));
      } catch (_) {}
    }
    if (!controller.isClosed) {
      controller.close();
    }
  };

  return controller.stream;
}


