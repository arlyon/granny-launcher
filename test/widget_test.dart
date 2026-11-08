import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granny_launcher/models/church_place.dart';
import 'package:granny_launcher/services/church_mode_service.dart';
import 'package:granny_launcher/ui/admin/church_mode_settings.dart';
import 'package:native_geofence/src/generated/platform_bindings.g.dart';

class NativeFixture {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  bool enabled = false;
  bool dndGranted = true;
  bool grantLocation = true;
  bool failRegistration = false;
  List<ChurchPlace> places = [];
  final registered = <String>{};
  final operations = <String>[];
  final created = <GeofenceWire>[];

  void install() {
    messenger.setMockMethodCallHandler(ChurchModeService.channel, (call) async {
      operations.add(call.method);
      if (call.method == 'getChurchMode') {
        return {
          'enabled': enabled,
          'places': jsonEncode(places.map((p) => p.toJson()).toList()),
          'active': false,
          'dndGranted': dndGranted,
          'locationGranted': grantLocation,
          'backgroundGranted': grantLocation,
          'locationEnabled': true,
        };
      }
      if (call.method == 'setChurchMode') {
        final args = call.arguments as Map;
        enabled = args['enabled'] as bool;
        places = (jsonDecode(args['places'] as String) as List)
            .map(
              (p) => ChurchPlace.fromJson(Map<String, dynamic>.from(p as Map)),
            )
            .toList();
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async {
        if (call.method == 'requestPermissions') {
          return {
            for (final id in call.arguments as List) id: grantLocation ? 1 : 0,
          };
        }
        return grantLocation ? 1 : 0;
      },
    );
    for (final method in [
      'initialize',
      'getGeofenceIds',
      'createGeofence',
      'removeGeofenceById',
      'reCreateAfterReboot',
    ]) {
      messenger.setMockDecodedMessageHandler<Object?>(
        BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.native_geofence.NativeGeofenceApi.$method',
          NativeGeofenceApi.pigeonChannelCodec,
        ),
        (message) async {
          operations.add(method);
          if (method == 'getGeofenceIds') return [registered.toList()];
          if (method == 'createGeofence') {
            if (failRegistration) {
              return ['registration-failed', 'Play services unavailable', null];
            }
            final fence = (message as List).first as GeofenceWire;
            created.add(fence);
            registered.add(fence.id);
          }
          if (method == 'removeGeofenceById') {
            registered.remove((message as List).first as String);
          }
          return [null];
        },
      );
    }
  }
}

/// Widget tests isolate rendering and auto-apply timing from the platform I/O
/// exercised by the monitoring contract tests above.
class UiService extends ChurchModeService {
  final NativeFixture native;
  UiService(this.native);

  @override
  List<ChurchPlace> get places => List.unmodifiable(native.places);
  @override
  String get summary => enabled ? 'Watching places' : 'Off';
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> setEnabled(bool value) async {
    enabled = value;
    notifyListeners();
    return true;
  }

  @override
  Future<bool> putPlace(ChurchPlace value) async {
    final index = native.places.indexWhere((p) => p.id == value.id);
    if (index < 0) {
      native.places.add(value);
    } else {
      native.places[index] = value;
    }
    notifyListeners();
    return true;
  }
}

ChurchPlace place({String name = 'Church', double latitude = 51.5}) =>
    ChurchPlace(name: name, latitude: latitude, longitude: -0.1);

Future<void> waitForIdle(ChurchModeService service) async {
  if (!service.busy) return;
  final done = Completer<void>();
  void listener() {
    if (!service.busy && !done.isCompleted) done.complete();
  }

  service.addListener(listener);
  try {
    await done.future;
  } finally {
    service.removeListener(listener);
  }
}

Widget app(Widget child) => MaterialApp(
  theme: ThemeData.dark(),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Place boundaries', () {
    test(
      'round trips, defaults to 500 m, and renames preserve tracking identity',
      () {
        final original = place();
        expect(original.radius, 500);
        expect(
          ChurchPlace.fromJson(original.toJson()).toJson(),
          original.toJson(),
        );
        expect(
          original.copyWith(name: 'Chapel').geofenceId,
          original.geofenceId,
        );
        expect(
          original.copyWith(radius: 1000).geofenceId,
          isNot(original.geofenceId),
        );
        expect(
          original.copyWith(latitude: 52).geofenceId,
          isNot(original.geofenceId),
        );
      },
    );

    test('rejects invalid and non-finite geometry', () {
      for (final latitude in [91.0, double.nan, double.infinity]) {
        expect(() => place(latitude: latitude), throwsArgumentError);
      }
      expect(() => place(name: ' '), throwsArgumentError);
      expect(() => place().copyWith(longitude: -181), throwsArgumentError);
      expect(() => place().copyWith(radius: 149), throwsArgumentError);
      expect(() => place().copyWith(radius: 5001), throwsArgumentError);
    });
  });

  group('Monitoring and persistence', () {
    late NativeFixture native;
    late ChurchModeService service;
    setUp(() {
      native = NativeFixture()..install();
      service = ChurchModeService();
    });
    tearDown(() => service.dispose());

    test(
      'disabled configuration persists without registering locations',
      () async {
        await service.initialize();
        expect(await service.putPlace(place()), true);
        expect(service.places, hasLength(1));
        expect(native.places.single.name, 'Church');
        expect(native.created, isEmpty);
        final reopened = ChurchModeService();
        await reopened.initialize();
        expect(reopened.places.single.toJson(), service.places.single.toJson());
        reopened.dispose();
      },
    );

    test(
      'enables enter and exit including initial state with a fresh identity',
      () async {
        final original = place();
        native.places = [original];
        await service.initialize();
        expect(await service.setEnabled(true), true);
        final fence = native.created.single;
        expect(fence.id, isNot(original.geofenceId));
        expect(fence.radiusMeters, 500);
        expect(
          fence.triggers,
          containsAll([GeofenceEvent.enter, GeofenceEvent.exit]),
        );
        expect(
          fence.androidSettings.initialTriggers,
          containsAll([GeofenceEvent.enter, GeofenceEvent.exit]),
        );
      },
    );

    test(
      'geometry replacement and disabling persist before unregistering',
      () async {
        native.enabled = true;
        native.places = [place()];
        await service.initialize();
        final oldId = service.places.single.geofenceId;
        native.operations.clear();
        expect(
          await service.putPlace(service.places.single.copyWith(radius: 1000)),
          true,
        );
        expect(native.registered, isNot(contains(oldId)));
        expect(
          native.operations.indexOf('setChurchMode'),
          lessThan(native.operations.indexOf('removeGeofenceById')),
        );
        native.operations.clear();
        expect(await service.setEnabled(false), true);
        expect(native.enabled, false);
        expect(native.registered, isEmpty);
        expect(
          native.operations.indexOf('setChurchMode'),
          lessThan(native.operations.indexOf('removeGeofenceById')),
        );
      },
    );

    test('removing the last place disables monitoring', () async {
      native.enabled = true;
      native.places = [place()];
      await service.initialize();
      expect(await service.removePlace(service.places.single.id), true);
      expect(native.enabled, false);
      expect(native.places, isEmpty);
      expect(native.registered, isEmpty);
    });

    test('rapid edits are queued rather than dropped while busy', () async {
      await service.initialize();
      final first = place();
      final results = await Future.wait([
        service.putPlace(first),
        service.putPlace(first.copyWith(name: 'Chapel')),
        service.putPlace(place(name: 'Community hall')),
      ]);
      expect(results, everyElement(true));
      expect(service.places.map((p) => p.name), ['Chapel', 'Community hall']);
    });

    test('denied location leaves monitoring off', () async {
      native.places = [place()];
      native.grantLocation = false;
      await service.initialize();
      expect(await service.setEnabled(true), false);
      expect(native.enabled, false);
      expect(service.error, contains('precise location'));
      expect(native.created, isEmpty);
    });

    test(
      'DND permission opens system access settings, without enabling',
      () async {
        native.places = [place()];
        native.dndGranted = false;
        await service.initialize();
        expect(await service.setEnabled(true), false);
        expect(native.operations, contains('openDndAccess'));
        expect(native.enabled, false);
      },
    );

    test(
      'registration failure is visible and retry recovers stored config',
      () async {
        native.enabled = true;
        native.places = [place()];
        native.failRegistration = true;
        await service.initialize();
        expect(service.error, isNotNull);
        expect(service.places, hasLength(1));
        native.failRegistration = false;
        expect(await service.retry(), true);
        expect(service.error, isNull);
        expect(native.registered, contains(service.places.single.geofenceId));
      },
    );
  });

  group('Settings interactions', () {
    late NativeFixture native;
    late ChurchModeService service;
    setUp(() {
      native = NativeFixture()..install();
      service = UiService(native);
    });

    testWidgets(
      'switch toggles without opening sheet; row opens sheet without toggling',
      (tester) async {
        native.places = [place()];
        await tester.runAsync(service.initialize);
        await tester.pumpWidget(app(ChurchModeSettings(service: service)));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('church-mode-toggle')));
          await waitForIdle(service);
        });
        await tester.pumpAndSettle();
        expect(service.enabled, true);
        expect(find.text('Add place'), findsNothing);
        await tester.tap(find.text('Church mode'));
        await tester.pumpAndSettle();
        expect(find.text('Add place'), findsOneWidget);
        expect(service.enabled, true);
        expect(find.text('Save'), findsNothing);
        expect(find.text('Cancel'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        service.dispose();
      },
    );

    testWidgets(
      'coordinates and radius apply without save, invalid edits preserve last boundary',
      (tester) async {
        await tester.runAsync(service.initialize);
        await tester.pumpWidget(app(ChurchPlaceEditor(service: service)));
        await tester.enterText(
          find.widgetWithText(TextField, 'Latitude'),
          '51.5',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Longitude'),
          '-0.1',
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(() => waitForIdle(service));
        await tester.pumpAndSettle();
        expect(service.places.single.radius, 500);
        final validId = service.places.single.geofenceId;
        await tester.enterText(
          find.widgetWithText(TextField, 'Latitude'),
          '999',
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(service.places.single.geofenceId, validId);
        await tester.enterText(
          find.widgetWithText(TextField, 'Latitude'),
          '52',
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(() => waitForIdle(service));
        await tester.pumpAndSettle();
        expect(service.places.single.latitude, 52);
        expect(service.places.single.geofenceId, isNot(validId));
        await tester.ensureVisible(find.byType(Slider));
        final slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChanged!(1000);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(() => waitForIdle(service));
        await tester.pumpAndSettle();
        expect(service.places.single.radius, 1000);
        await tester.pumpWidget(const SizedBox.shrink());
        service.dispose();
      },
    );

    testWidgets(
      'dismissing before debounce still persists the final valid edit',
      (tester) async {
        final original = place();
        native.places = [original];
        await tester.runAsync(service.initialize);
        await tester.pumpWidget(
          app(ChurchPlaceEditor(service: service, place: original)),
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Name'),
          'Chapel',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => waitForIdle(service));
        await tester.pumpAndSettle();
        expect(service.places.single.name, 'Chapel');
        service.dispose();
      },
    );
  });
}
