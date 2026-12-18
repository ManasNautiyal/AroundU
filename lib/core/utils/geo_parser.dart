import 'dart:typed_data';

/// Parses PostGIS / GeoJSON / WKT / RPC coordinate fields into a normalized
/// coordinate map (`latitude`, `longitude`, `geopoint`), or returns `null`.
Map<String, dynamic>? parseGeoLocation(Map<String, dynamic> map) {
  final directLat = (map['lat_val'] ?? map['latitude']) as num?;
  final directLng = (map['lng_val'] ?? map['longitude']) as num?;
  if (directLat != null && directLng != null) {
    final lat = directLat.toDouble();
    final lng = directLng.toDouble();
    if (_isValidLatLng(lat, lng)) {
      return _normalizedPoint(lat, lng);
    }
  }

  final loc = map['location'];
  if (loc == null) return null;

  if (loc is Map) {
    final locMap = Map<String, dynamic>.from(loc);

    final lat = (locMap['latitude'] as num?)?.toDouble();
    final lng = (locMap['longitude'] as num?)?.toDouble();
    if (lat != null && lng != null && _isValidLatLng(lat, lng)) {
      return _normalizedPoint(lat, lng);
    }

    final gp = locMap['geopoint'];
    if (gp is Map) {
      final gpLat = (gp['latitude'] as num?)?.toDouble();
      final gpLng = (gp['longitude'] as num?)?.toDouble();
      if (gpLat != null && gpLng != null && _isValidLatLng(gpLat, gpLng)) {
        return _normalizedPoint(gpLat, gpLng);
      }
    }

    // GeoJSON Point: {"type": "Point", "coordinates": [lng, lat]}
    final coords = locMap['coordinates'];
    if (coords is List && coords.length >= 2) {
      final geoLng = (coords[0] as num?)?.toDouble();
      final geoLat = (coords[1] as num?)?.toDouble();
      if (geoLat != null && geoLng != null && _isValidLatLng(geoLat, geoLng)) {
        return _normalizedPoint(geoLat, geoLng);
      }
    }

    return null;
  }

  if (loc is String && loc.trim().isNotEmpty) {
    final s = loc.trim();

    // 1. WKT POINT(lng lat) or SRID=4326;POINT(lng lat)
    final pointIdx = s.toUpperCase().indexOf('POINT');
    if (pointIdx != -1) {
      final parenStart = s.indexOf('(', pointIdx);
      final parenEnd = s.indexOf(')', parenStart);
      if (parenStart != -1 && parenEnd != -1) {
        final rawCoords = s.substring(parenStart + 1, parenEnd).trim();
        final parts = rawCoords.split(RegExp(r'\s+'));
        if (parts.length >= 2) {
          final lng = double.tryParse(parts[0]);
          final lat = double.tryParse(parts[1]);
          if (lat != null && lng != null && _isValidLatLng(lat, lng)) {
            return _normalizedPoint(lat, lng);
          }
        }
      }
    }

    // 2. PostGIS EWKB / WKB Hex Point (e.g. 0101000020E6100000...)
    final ewkb = _parseEwkbPointHex(s);
    if (ewkb != null) {
      return ewkb;
    }
  }

  return null;
}

Map<String, dynamic>? _parseEwkbPointHex(String hex) {
  final clean = hex.trim();
  // Minimum 21 bytes (42 hex chars) without SRID, or 25 bytes (50 hex chars) with SRID
  if (clean.length < 42 || clean.length.isOdd) return null;
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(clean)) return null;

  try {
    final bytes = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    final bd = ByteData.sublistView(bytes);
    final endian = bytes[0] == 1
        ? Endian.little
        : (bytes[0] == 0 ? Endian.big : null);
    if (endian == null) return null;

    final geomType = bd.getUint32(1, endian);
    final baseType = geomType & 0xFF;
    if (baseType != 1) return null; // Not a Point

    final hasSrid = (geomType & 0x20000000) != 0;
    final offset = hasSrid ? 9 : 5;
    if (bytes.length < offset + 16) return null;

    final lng = bd.getFloat64(offset, endian);
    final lat = bd.getFloat64(offset + 8, endian);
    if (!_isValidLatLng(lat, lng)) return null;

    return _normalizedPoint(lat, lng);
  } catch (_) {
    return null;
  }
}

bool _isValidLatLng(double lat, double lng) {
  return lat.isFinite &&
      lng.isFinite &&
      lat >= -90.0 &&
      lat <= 90.0 &&
      lng >= -180.0 &&
      lng <= 180.0;
}

Map<String, dynamic> _normalizedPoint(double lat, double lng) {
  return <String, dynamic>{
    'latitude': lat,
    'longitude': lng,
    'geopoint': <String, dynamic>{'latitude': lat, 'longitude': lng},
  };
}


