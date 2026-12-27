import 'dart:async';
import 'dart:convert';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/church_place.dart';
import 'preview_device.dart';

/// Runs in the plugin's headless engine, not MainActivity's engine. Use the
/// registered android_intent_plus plugin to reach our private native receiver;
/// activity-only MethodChannels are not available here.
@pragma('vm:entry-point')
Future<void> churchGeofenceChanged(GeofenceCallbackParams params) async {
  if (params.event != GeofenceEvent.enter &&
      params.event != GeofenceEvent.exit) {
    return;
  }
  await AndroidIntent(
    action: 'com.example.granny_launcher.CHURCH_GEOFENCE',
    package: 'com.example.granny_launcher',
    componentName: 'com.example.granny_launcher.ChurchModeReceiver',
    arguments: {
      'ids': jsonEncode(params.geofences.map((g) => g.id).toList()),
      'inside': params.event == GeofenceEvent.enter,
      'triggeredAt':
          params.triggeredAt?.millisecondsSinceEpoch ??
          DateTime.now().millisecondsSinceEpoch,
    },
  ).sendBroadcast();
}

class ChurchModeService extends ChangeNotifier {
  static final instance = ChurchModeService();
  static const channel = MethodChannel('granny_launcher/church_mode');

  List<ChurchPlace> _places = [];
  List<ChurchPlace> get places => List.unmodifiable(_places);
  bool enabled = false;
  bool active = false;
  bool dndGranted = false;
  bool locationGranted = false;
  bool backgroundGranted = false;
  bool locationEnabled = false;
  bool busy = false;
  String? error;
  bool _initialized = false;
  Future<void> _queue = Future.value();
  int _pending = 0;

  String get summary {
    if (error != null) return error!;
    if (!enabled) return _places.isEmpty ? 'Add a place to get started' : 'Off';
    if (!dndGranted || !locationGranted || !backgroundGranted) {
      return 'Permission needed. Tap to configure.';
    }
    if (!locationEnabled) return 'Location services are off';
    return active
        ? 'Do Not Disturb active here'
        : 'Watching ${_places.length} place(s)';
  }

  Future<void> initialize() async {
    if (_initialized || busy) return;
    _initialized = true;
    if (preview != null) {
      _places = [
        ChurchPlace(name: 'St Mary’s', latitude: 51.5, longitude: -0.12),
      ];
      dndGranted = locationGranted = backgroundGranted = locationEnabled = true;
      return;
    }
    await _run(() async {
      await refresh();
      await NativeGeofenceManager.instance.initialize();
      await _syncGeofences();
      if (enabled) await NativeGeofenceManager.instance.reCreateAfterReboot();
    });
  }

  Future<void> refresh() async {
    if (preview != null) return;
    final data = await channel.invokeMapMethod<String, dynamic>(
      'getChurchMode',
    );
    if (data == null) throw StateError('Church mode is unavailable.');
    _places = (jsonDecode(data['places'] as String) as List)
        .map((p) => ChurchPlace.fromJson(Map<String, dynamic>.from(p as Map)))
        .toList();
    enabled = data['enabled'] as bool;
    active = data['active'] as bool;
    dndGranted = data['dndGranted'] as bool;
    locationGranted = data['locationGranted'] as bool;
    backgroundGranted = data['backgroundGranted'] as bool;
    locationEnabled = data['locationEnabled'] as bool;
    notifyListeners();
  }

  Future<bool> _run(Future<void> Function() action) {
    _pending++;
    busy = true;
    notifyListeners();
    final result = _queue.then((_) async {
      error = null;
      try {
        await action();
        return true;
      } catch (e) {
        error = e is PlatformException ? e.message ?? e.code : e.toString();
        return false;
      } finally {
        _pending--;
        busy = _pending > 0;
        notifyListeners();
      }
    });
    _queue = result.then((_) {});
    return result;
  }

  Future<void> _save(bool nextEnabled, List<ChurchPlace> nextPlaces) async {
    if (preview != null) {
      _places = nextPlaces;
      enabled = nextEnabled;
      return;
    }
    // Persist the authoritative config first. Old/deleted geofence events are
    // then ignored even if removing a geofence fails or callbacks are queued.
    await channel.invokeMethod<void>('setChurchMode', {
      'enabled': nextEnabled,
      'places': jsonEncode(nextPlaces.map((p) => p.toJson()).toList()),
    });
    await refresh();
    await NativeGeofenceManager.instance.initialize();
    await _syncGeofences();
  }

  Future<bool> setEnabled(bool value) => _run(() async {
    if (value && _places.isEmpty) throw StateError('Add a place first.');
    if (value) {
      await _requestLocation();
      await refresh();
      if (!dndGranted) {
        await channel.invokeMethod<void>('openDndAccess');
        throw StateError(
          'Allow Do Not Disturb access, then switch church mode on.',
        );
      }
      if (!locationEnabled) {
        throw StateError('Turn on location services first.');
      }
    }
    // New identities on each activation reject events queued before a disable.
    final next = value
        ? _places
              .map(
                (p) => ChurchPlace(
                  id: p.id,
                  name: p.name,
                  latitude: p.latitude,
                  longitude: p.longitude,
                  radius: p.radius,
                ),
              )
              .toList()
        : _places;
    await _save(value, next);
  });

  Future<bool> putPlace(ChurchPlace place) => _run(() async {
    final next = [..._places];
    final index = next.indexWhere((p) => p.id == place.id);
    if (index < 0) {
      if (next.length >= 20) throw StateError('You can add up to 20 places.');
      next.add(place);
    } else {
      next[index] = place;
    }
    await _save(enabled, next);
  });

  Future<bool> removePlace(String id) => _run(() async {
    final next = _places.where((p) => p.id != id).toList();
    await _save(enabled && next.isNotEmpty, next);
  });

  Future<bool> retry() => _run(() async {
    if (preview != null) return;
    await refresh();
    await NativeGeofenceManager.instance.initialize();
    await _syncGeofences();
    if (enabled) await NativeGeofenceManager.instance.reCreateAfterReboot();
  });

  Future<void> _requestLocation() async {
    if (preview != null) return;
    await channel.invokeMethod<void>('leaveLockTask');
    if (!await Permission.locationWhenInUse.request().isGranted) {
      throw StateError('Allow precise location access in Android settings.');
    }
    if (!await Permission.locationAlways.request().isGranted) {
      throw StateError(
        'Allow location access all the time in Android settings.',
      );
    }
  }

  Future<Position> currentLocation() async {
    if (preview != null) {
      return Position(
        latitude: 51.5,
        longitude: -0.12,
        timestamp: DateTime.now(),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
    }
    await channel.invokeMethod<void>('leaveLockTask');
    if (!await Permission.locationWhenInUse.request().isGranted) {
      throw StateError('Allow precise location access first.');
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('Turn on location services first.');
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 25),
      ),
    );
  }

  Future<void> openDndSettings() async {
    if (preview case final device?) {
      return device.simulate('Do Not Disturb settings');
    }
    await _run(() => channel.invokeMethod<void>('openDndSettings'));
  }

  Future<void> openAppSettings() async {
    if (preview case final device?) return device.simulate('Location settings');
    await _run(() => channel.invokeMethod<void>('openAppSettings'));
  }

  Future<void> _syncGeofences() async {
    final manager = NativeGeofenceManager.instance;
    final registered = await manager.getRegisteredGeofenceIds();
    final desired = enabled
        ? _places.map((p) => p.geofenceId).toSet()
        : <String>{};
    for (final id in registered.where((id) => id.startsWith('church_'))) {
      if (!desired.contains(id)) await manager.removeGeofenceById(id);
    }
    if (!enabled) return;
    if (!dndGranted ||
        !locationGranted ||
        !backgroundGranted ||
        !locationEnabled) {
      throw StateError(
        'Church mode needs DND, precise/background location and location services.',
      );
    }
    for (final place in _places) {
      if (registered.contains(place.geofenceId)) continue;
      await manager.createGeofence(
        Geofence(
          id: place.geofenceId,
          location: Location(
            latitude: place.latitude,
            longitude: place.longitude,
          ),
          radiusMeters: place.radius,
          triggers: {GeofenceEvent.enter, GeofenceEvent.exit},
          iosSettings: const IosGeofenceSettings(initialTrigger: true),
          androidSettings: const AndroidGeofenceSettings(
            initialTriggers: {GeofenceEvent.enter, GeofenceEvent.exit},
          ),
        ),
        churchGeofenceChanged,
      );
    }
  }
}
