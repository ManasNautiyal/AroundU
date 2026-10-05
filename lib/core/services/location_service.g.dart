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
String _$userPositionHash() => r'ebf663f71facc6ff109f5e5f2019beaebc8ca802';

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
String _$geoQueryCenterHash() => r'b0a064a2ca29858c837b0aeff8a8f76848824592';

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
