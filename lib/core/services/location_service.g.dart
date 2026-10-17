// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'location_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$locationServiceHash() => r'f7b3dbe3e362693a99dbd0c857f576f80a3f5f74';

/// See also [locationService].
@ProviderFor(locationService)
final locationServiceProvider = AutoDisposeProvider<LocationService>.internal(
  locationService,
  name: r'locationServiceProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$locationServiceHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef LocationServiceRef = AutoDisposeProviderRef<LocationService>;
String _$userPositionHash() => r'2d73a11d6e54a60c366f6ef83a665d1dd3bc5104';

/// See also [userPosition].
@ProviderFor(userPosition)
final userPositionProvider = AutoDisposeStreamProvider<Position>.internal(
  userPosition,
  name: r'userPositionProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$userPositionHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef UserPositionRef = AutoDisposeStreamProviderRef<Position>;
String _$geoQueryCenterHash() => r'85532435bd9d56e7018aa7fb1cb188094faaaaf0';

/// See also [GeoQueryCenter].
@ProviderFor(GeoQueryCenter)
final geoQueryCenterProvider =
    NotifierProvider<GeoQueryCenter, Position?>.internal(
      GeoQueryCenter.new,
      name: r'geoQueryCenterProvider',
      debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
          ? null
          : _$geoQueryCenterHash,
      dependencies: null,
      allTransitiveDependencies: null,
    );

typedef _$GeoQueryCenter = Notifier<Position?>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
