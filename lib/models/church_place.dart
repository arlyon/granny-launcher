import 'dart:math';

/// A named circular quiet zone. Geometry changes get a new geofence identity so
/// delayed events from the old boundary cannot change the current DND state.
class ChurchPlace {
  static final _random = Random.secure();
  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 32)}';

  final String id;
  final String geofenceId;
  final String name;
  final double latitude;
  final double longitude;
  final double radius;

  factory ChurchPlace({
    String? id,
    String? geofenceId,
    required String name,
    required double latitude,
    required double longitude,
    double radius = 500,
  }) {
    if (name.trim().isEmpty ||
        !latitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        !longitude.isFinite ||
        longitude < -180 ||
        longitude > 180 ||
        !radius.isFinite ||
        radius < 150 ||
        radius > 5000) {
      throw ArgumentError(
        'Enter a name, valid coordinates and a 150–5000 m radius.',
      );
    }
    final placeId = id ?? newId();
    return ChurchPlace._(
      placeId,
      geofenceId ?? 'church_${newId()}',
      name.trim(),
      latitude,
      longitude,
      radius,
    );
  }

  const ChurchPlace._(
    this.id,
    this.geofenceId,
    this.name,
    this.latitude,
    this.longitude,
    this.radius,
  );

  ChurchPlace copyWith({
    String? name,
    double? latitude,
    double? longitude,
    double? radius,
  }) {
    final geometryChanged =
        (latitude != null && latitude != this.latitude) ||
        (longitude != null && longitude != this.longitude) ||
        (radius != null && radius != this.radius);
    return ChurchPlace(
      id: id,
      geofenceId: geometryChanged ? null : geofenceId,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      radius: radius ?? this.radius,
    );
  }

  factory ChurchPlace.fromJson(Map<String, dynamic> json) => ChurchPlace(
    id: json['id'] as String,
    geofenceId: json['geofenceId'] as String,
    name: json['name'] as String,
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    radius: (json['radius'] as num).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'geofenceId': geofenceId,
    'name': name,
    'latitude': latitude,
    'longitude': longitude,
    'radius': radius,
  };
}
