import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'location_service.g.dart';

/// How long to wait before retrying the position stream after a failure.
const _kStreamRetryDelay = Duration(seconds: 5);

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
          notificationTitle: "AroundU active nearby",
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
      'Location is turned off on your device. Please turn it on to find people nearby.';
}

class LocationPermissionDeniedException implements Exception {
  const LocationPermissionDeniedException();
  @override
  String toString() =>
      'Location permission was denied. Please allow location access to discover nearby profiles.';
}

class LocationPermissionDeniedForeverException implements Exception {
  const LocationPermissionDeniedForeverException();
  @override
  String toString() =>
      'Location permission is permanently denied. Please enable it in your device settings.';
}

@riverpod
LocationService locationService(LocationServiceRef ref) {
  return LocationService();
}

@riverpod
Stream<Position> userPosition(UserPositionRef ref) async* {
  final locStatusAsync = ref.watch(locationPermissionAndServiceStatusProvider);
  if (locStatusAsync.isLoading) {
    // Waiting for location service & permission check
    return;
  }

  final isLocationOk = locStatusAsync.valueOrNull ?? false;
  if (!isLocationOk) {
    final locService = ref.watch(locationServiceProvider);
    final serviceEnabled = await locService.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationServiceDisabledException();
    }
    final permission = await locService.checkPermission();
    if (permission == LocationPermission.deniedForever) {
      throw const LocationPermissionDeniedForeverException();
    }
    throw const LocationPermissionDeniedException();
  }
  final locService = ref.watch(locationServiceProvider);

  // 1. Try to emit an initial position quickly
  Position? currentPos;
  try {
    currentPos = await locService.getCurrentPosition();
    debugPrint('LOCATION: Got current position');
  } catch (e) {
    debugPrint('LOCATION: getCurrentPosition failed: $e');
    // Try last known as fallback
    try {
      currentPos = await Geolocator.getLastKnownPosition();
      if (currentPos != null) {
        debugPrint('LOCATION: Using last known position');
      } else {
        debugPrint('LOCATION: No last known position available');
      }
    } catch (e2) {
      debugPrint('LOCATION: getLastKnownPosition also failed: $e2');
    }
  }

  if (currentPos != null) {
    yield currentPos;
  }

  // 2. Listen to position stream — this is the primary source of ongoing updates.
  //    Retry up to 3 times with a delay if the stream errors out (e.g. brief
  //    permission hiccup or GPS cold-start timeout).
  int retries = 0;
  const maxRetries = 3;

  while (retries < maxRetries) {
    try {
      debugPrint('LOCATION: Starting position stream (attempt ${retries + 1})');
      final stream = locService.getPositionStream();
      await for (final pos in stream) {
        debugPrint('LOCATION: Stream emitted position update');
        yield pos;
        retries = 0; // Reset retry count on successful emission
      }
      // Stream ended normally
      debugPrint('LOCATION: Position stream ended normally');
      break;
    } catch (e) {
      retries++;
      debugPrint('LOCATION: Position stream error (attempt $retries/$maxRetries): $e');
      if (retries < maxRetries) {
        await Future.delayed(_kStreamRetryDelay);
      }
    }
  }

  if (retries >= maxRetries && currentPos == null) {
    debugPrint('LOCATION: All stream retries exhausted. Position updates stopped.');
    throw Exception(
      'Unable to acquire GPS location. Please check your connection and tap Scan Again.',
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
    debugPrint('[locationPermissionStatus] check error: $e');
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
