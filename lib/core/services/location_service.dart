import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../utils/input_sanitizer.dart';

part 'location_service.g.dart';

/// How long to wait before retrying the position stream after a failure.
const _kStreamRetryDelay = Duration(seconds: 5);

/// Filters unstable GPS fixes before they reach discovery, chat rooms, and
/// location writes.
///
/// A fix farther than [acceptRadiusMeters] from the accepted position is
/// treated as a jump. A jump is ignored unless it repeats at the same place
/// ([confirmationsRequired] times in a row) or is clearly more accurate than
/// the accepted fix. This stops a device or browser that alternates between
/// two distant fixes (for example Wi-Fi and network location) from moving the
/// search center and hiding nearby people and rooms.
class PositionStabilizer {
  static const double acceptRadiusMeters = 200.0;
  static const double candidateRadiusMeters = 250.0;
  static const int confirmationsRequired = 3;

  Position? _stable;
  Position? _candidate;
  int _candidateCount = 0;

  Position? get stablePosition => _stable;

  /// Accepts [position] as the starting point without any filtering.
  void seed(Position position) {
    _stable = position;
    _candidate = null;
    _candidateCount = 0;
  }

  /// Returns [next] when it is accepted as the stable position, or `null` when
  /// it is an unconfirmed jump that should be ignored.
  Position? add(Position next) {
    final stable = _stable;
    if (stable == null) {
      seed(next);
      return next;
    }

    final distance = Geolocator.distanceBetween(
      stable.latitude,
      stable.longitude,
      next.latitude,
      next.longitude,
    );
    if (distance <= acceptRadiusMeters) {
      _stable = next;
      _candidate = null;
      _candidateCount = 0;
      return next;
    }

    // A much more accurate fix wins at once (for example a real GPS fix
    // replacing a coarse network guess).
    if (_isClearlyMoreAccurate(next, stable)) {
      seed(next);
      return next;
    }

    final candidate = _candidate;
    final matchesCandidate = candidate != null &&
        Geolocator.distanceBetween(
              candidate.latitude,
              candidate.longitude,
              next.latitude,
              next.longitude,
            ) <=
            candidateRadiusMeters;
    if (matchesCandidate) {
      _candidateCount++;
      _candidate = next;
    } else {
      _candidate = next;
      _candidateCount = 1;
    }

    if (_candidateCount >= confirmationsRequired) {
      seed(next);
      return next;
    }
    return null;
  }

  static bool _isClearlyMoreAccurate(Position candidate, Position current) {
    final candidateAccuracy = candidate.accuracy;
    final currentAccuracy = current.accuracy;
    if (!candidateAccuracy.isFinite || candidateAccuracy <= 0) return false;
    if (!currentAccuracy.isFinite || currentAccuracy <= 0) return false;
    return candidateAccuracy + 50 <= currentAccuracy &&
        candidateAccuracy <= currentAccuracy * 0.8;
  }
}

class LocationService {
  /// Check if location services are enabled on the device.
  Future<bool> isLocationServiceEnabled() async {
    return await Geolocator.isLocationServiceEnabled();
  }

  /// Check the current permission status.
  Future<LocationPermission> checkPermission() async {
    return await Geolocator.checkPermission();
  }

  /// Request permission to access location.
  Future<LocationPermission> requestPermission() async {
    return await Geolocator.requestPermission();
  }

  /// Returns the cached OS position if available (mobile only) for instant
  /// warm startup while a fresh GPS fix is being acquired.
  Future<Position?> getLastKnownPosition() async {
    if (kIsWeb) return null;
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  /// Acquires a fast coarse position on Web (Wi-Fi/IP) so initial discovery
  /// does not stall for 25s waiting for a high-accuracy browser fix.
  Future<Position?> getFastInitialPosition() async {
    if (!kIsWeb) return getLastKnownPosition();
    try {
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: const Duration(seconds: 6),
      );
    } catch (_) {
      return null;
    }
  }

  /// Get the current position of the user once.
  Future<Position> getCurrentPosition() async {
    final serviceEnabled = await isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationServiceDisabledException();
    }

    var permission = await checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await requestPermission();
      if (permission == LocationPermission.denied) {
        throw const LocationPermissionDeniedException();
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationPermissionDeniedForeverException();
    }

    if (kIsWeb) {
      // On Web browsers, geolocation uses IP/WiFi triangulation which can take up to 25s
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 25),
      );
    }

    try {
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 8),
      );
    } catch (_) {
      // Check cached last known position first to avoid multi-second indoor stalls
      try {
        final lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null) {
          return lastKnown;
        }
      } catch (_) {}
      // Fallback to medium accuracy (uses cell tower / WiFi) if GPS takes too long indoors
      try {
        return await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 5),
        );
      } catch (_) {
        // Final fallback to low accuracy
        return await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.low,
          timeLimit: const Duration(seconds: 5),
        );
      }
    }
  }

  /// Get a stream of position updates.
  Stream<Position> getPositionStream() {
    return Geolocator.getPositionStream(
      locationSettings: _getLocationSettings(),
    );
  }

  /// Configure platform-specific location settings for battery efficiency and background tracking.
  LocationSettings _getLocationSettings() {
    if (kIsWeb) {
      return const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 15, // 15m filter ignores GPS drift while stationary
        intervalDuration: const Duration(
          seconds: 15,
        ), // 15 seconds interval balances real-time proximity with battery life
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationText:
              "AroundU is running in the background to discover nearby connections.",
          notificationTitle: "AroundU nearby",
          enableWakeLock: false, // Save battery by allowing deep sleep
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 15,
        activityType: ActivityType.other,
        pauseLocationUpdatesAutomatically: true,
        showBackgroundLocationIndicator: true,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 15,
    );
  }
}

class LocationServiceDisabledException implements Exception {
  const LocationServiceDisabledException();
  @override
  String toString() =>
      'Location is off. Turn it on to see people nearby.';
}

class LocationPermissionDeniedException implements Exception {
  const LocationPermissionDeniedException();
  @override
  String toString() =>
      'Location access was denied. Allow it to see people nearby.';
}

class LocationPermissionDeniedForeverException implements Exception {
  const LocationPermissionDeniedForeverException();
  @override
  String toString() =>
      'Location access is off. Enable it in Settings to see people nearby.';
}

@riverpod
LocationService locationService(LocationServiceRef ref) {
  return LocationService();
}

@riverpod
Stream<Position> userPosition(UserPositionRef ref) async* {
  // This generator can outlive its provider: when a watched dependency
  // changes (permission status) or the provider is invalidated, Riverpod
  // starts a fresh invocation while this one may still be awaiting a
  // permission check. Throwing/yielding from the superseded invocation
  // surfaces on Web as "Uncaught (in promise) DartError: Location access
  // was denied...", even though the live invocation succeeds. Track
  // disposal and exit silently instead.
  var isDisposed = false;
  ref.onDispose(() => isDisposed = true);

  final locStatusAsync = ref.watch(locationPermissionAndServiceStatusProvider);
  final locService = ref.watch(locationServiceProvider);
  if (locStatusAsync.isLoading && !locStatusAsync.hasValue) {
    // Waiting for initial location service & permission check
    return;
  }

  final isLocationOk = locStatusAsync.valueOrNull ?? false;
  if (!isLocationOk) {
    final serviceEnabled = await locService.isLocationServiceEnabled();
    if (isDisposed) return;
    if (!serviceEnabled) {
      throw const LocationServiceDisabledException();
    }
    final permission = await locService.checkPermission();
    if (isDisposed) return;
    if (permission == LocationPermission.deniedForever) {
      throw const LocationPermissionDeniedForeverException();
    }
    throw const LocationPermissionDeniedException();
  }

  // 1. Warm start immediately using last-known OS position (or quick medium fix on Web)
  //    so UI and nearby discovery don't hang on "Scanning for people nearby".
  Position? currentPos;
  try {
    final warmPos = await locService.getFastInitialPosition();
    if (isDisposed) return;
    if (warmPos != null) {
      currentPos = warmPos;
      appLog('LOCATION: Warm-started with cached/fast position');
      yield warmPos;
    }
  } catch (_) {}

  // 2. Acquire a fresh high-accuracy position and refine only if needed
  try {
    final freshPos = await locService.getCurrentPosition();
    if (isDisposed) return;
    appLog('LOCATION: Got current position');
    final shouldEmit = currentPos == null ||
        Geolocator.distanceBetween(
              currentPos.latitude,
              currentPos.longitude,
              freshPos.latitude,
              freshPos.longitude,
            ) >=
            25.0;
    currentPos = freshPos;
    if (shouldEmit) {
      yield freshPos;
    }
  } catch (e) {
    appLog('LOCATION: getCurrentPosition failed: $e');
    if (isDisposed) return;
    if (currentPos == null) {
      try {
        currentPos = await locService.getLastKnownPosition();
        if (isDisposed) return;
        if (currentPos != null) {
          appLog('LOCATION: Using last known position');
          yield currentPos;
        } else {
          appLog('LOCATION: No last known position available');
        }
      } catch (e2) {
        appLog('LOCATION: getLastKnownPosition also failed: $e2');
      }
    }
  }

  // 3. Listen to position stream primary source of ongoing movement updates.
  //    Retry up to 3 times with a delay if the stream errors out.
  //    The stabilizer ignores unstable jumps so discovery and room search
  //    keep one steady center and do not make extra server calls.
  final stabilizer = PositionStabilizer();
  if (currentPos != null) {
    stabilizer.seed(currentPos);
  }
  int retries = 0;
  const maxRetries = 3;

  while (retries < maxRetries && !isDisposed) {
    try {
      appLog('LOCATION: Starting position stream (attempt ${retries + 1})');
      final stream = locService.getPositionStream();
      await for (final pos in stream) {
        if (isDisposed) return;
        final stablePos = stabilizer.add(pos);
        if (stablePos == null) {
          appLog('LOCATION: Ignored unstable position jump');
          continue;
        }
        appLog('LOCATION: Stream emitted position update');
        currentPos = stablePos;
        yield stablePos;
        retries = 0; // Reset retry count on successful emission
      }
      // Stream ended normally
      appLog('LOCATION: Position stream ended normally');
      break;
    } catch (e) {
      retries++;
      appLog('LOCATION: Position stream error (attempt $retries/$maxRetries): $e');
      if (retries < maxRetries) {
        await Future.delayed(_kStreamRetryDelay);
      }
    }
  }

  if (retries >= maxRetries && currentPos == null) {
    appLog('LOCATION: All stream retries exhausted. Position updates stopped.');
    if (isDisposed) return;
    throw Exception(
      'Couldn\'t get your location. Check your connection and tap Scan Again.',
    );
  }
}

final locationPermissionAndServiceStatusProvider = FutureProvider<bool>((
  ref,
) async {
  try {
    final locService = ref.watch(locationServiceProvider);
    final serviceEnabled = await locService.isLocationServiceEnabled().timeout(
      const Duration(seconds: 6),
      onTimeout: () => false,
    );
    if (!serviceEnabled) {
      return false;
    }
    final permission = await locService.checkPermission().timeout(
      const Duration(seconds: 6),
      onTimeout: () => LocationPermission.denied,
    );
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return false;
    }
    return true;
  } catch (e) {
    appLog('[locationPermissionStatus] check error: $e');
    return false;
  }
});

@Riverpod(keepAlive: true)
class GeoQueryCenter extends _$GeoQueryCenter {
  @override
  Position? build() {
    ref.listen(userPositionProvider, (previous, next) {
      final newPos = next.valueOrNull;
      if (newPos != null) {
        final currentPos = state;
        if (currentPos == null) {
          state = newPos;
        } else {
          final distance = Geolocator.distanceBetween(
            currentPos.latitude,
            currentPos.longitude,
            newPos.latitude,
            newPos.longitude,
          );
          // Re-query when user moves more than 200 m, aligned with the
          // 50-300 m discovery range so nearby users stay up-to-date.
          if (distance > 200) {
            state = newPos;
          }
        }
      }
    });

    // Eagerly seed with a position if available; if null the listener
    // above will assign it as soon as the first emission arrives.
    final initialPos = ref.read(userPositionProvider).valueOrNull;
    if (initialPos != null) {
      return initialPos;
    }

    // Schedule a deferred read so we pick up the first emission even
    // if it arrives between build() and the listener registration.
    Future.microtask(() {
      final pos = ref.read(userPositionProvider).valueOrNull;
      if (pos != null && state == null) {
        state = pos;
      }
    });

    return null;
  }

  void setCenter(Position position) {
    state = position;
  }
}


