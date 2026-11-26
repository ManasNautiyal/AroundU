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
      if (!isDisposed && !controller.isClosed) {
        controller.add(result);
      }
    } catch (_) {
      if (!isDisposed && !controller.isClosed) {
        controller.add(onErrorValue());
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

/// Emits an initial filtered REST snapshot via [fetchSnapshot] and keeps it
/// updated using user-scoped Postgres Changes listeners on a single channel,
/// [localChangeTrigger], and foreground resume refreshes.
Stream<List<T>> scopedRealtimeListStream<T>({
  required SupabaseClient client,
  required String channelName,
  required List<RealtimeFilterSpec> changeListeners,
  required Future<List<T>> Function() fetchSnapshot,
  Duration debounce = const Duration(milliseconds: 250),
  Duration resumeMinGap = const Duration(seconds: 15),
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
      lastFetchAt = DateTime.now();
      if (!isDisposed && !controller.isClosed) {
        controller.add(rows);
      }
    } catch (_) {
      if (!isDisposed && !controller.isClosed) {
        controller.add(const []);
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
          callback: (_) => scheduleRefresh(),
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
