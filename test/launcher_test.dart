import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granny_launcher/main.dart';
import 'package:granny_launcher/models/app_contact.dart';
import 'package:granny_launcher/services/notif_service.dart';
import 'package:granny_launcher/services/weather_service.dart';
import 'package:granny_launcher/ui/admin_overlay.dart';
import 'package:granny_launcher/ui/home_screen.dart';
import 'package:granny_launcher/ui/home_tab.dart';
import 'package:granny_launcher/ui/notif_tab.dart';
import 'package:granny_launcher/ui/widgets/app_icon_tile.dart';
import 'package:granny_launcher/ui/widgets/contact_card.dart';
import 'package:granny_launcher/ui/widgets/notif_tile.dart';
import 'package:granny_launcher/ui/widgets/sos_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object> entry(String kind, String thread, int time) => {
  'kind': kind,
  'thread': thread,
  'time': time,
  'title': 'Sarah',
  'body': 'Hello',
};

void main() {
  test('one person, separate reply targets; never match by display name', () {
    final inbox = Inbox({
      'rows': [
        {...entry('sms', 'sms:123', 2), 'contact': '9'},
        {...entry('chat', 'whatsapp:5', 4), 'contact': '9', 'key': 'wa:5'},
        {...entry('call', 'call:456', 3), 'contact': '9'},
        entry('chat', 'messenger:5', 1),
        entry('chat', 'other:5', 6),
        entry('alert', 'calendar:5', 5),
      ],
    });
    expect(inbox.messages.keys, [
      'thread:other:5',
      'contact:9',
      'thread:messenger:5',
    ]);
    expect(inbox.messages['contact:9']!.map((e) => e.thread), [
      'whatsapp:5',
      'call:456',
      'sms:123',
    ]);
    expect(inbox.alerts.single.thread, 'calendar:5');
  });

  test(
    'match numbers without contact permission; newer messages survive Done',
    () {
      final inbox = Inbox({
        'rows': [
          {...entry('sms', 'sms:123', 4), 'number': '123', 'handled': 3},
          {...entry('call', 'call:123', 3), 'number': '123'},
          {...entry('call', 'call:456', 2), 'number': '456', 'handled': 2},
        ],
      });
      expect(inbox.messages.values.single.length, 2);
    },
  );

  testWidgets('tour unlocks only after a correct PIN and can close', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    Navigator.of(
      tester.element(find.byType(Scaffold)),
    ).push(MaterialPageRoute<void>(builder: (_) => const AdminOverlay()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.enterText(find.byType(EditableText), '1234');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Incorrect PIN'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '1996');
    await tester.pump();
    expect(find.text('Admin Settings'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(AdminOverlay), findsNothing);
  });

  testWidgets('tour SOS completes without starting the phone flow', (
    tester,
  ) async {
    var holds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SosButton(sosNumber: null, onDemoHold: () => holds++),
        ),
      ),
    );
    final held = await tester.startGesture(
      tester.getCenter(find.text('Hold for SOS')),
    );
    await tester.pump(const Duration(seconds: 2));
    await held.up();
    expect(holds, 1);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
    'SOS cancels on tap, early release or drag out; a full hold activates once',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SosButton(sosNumber: null))),
      );
      final button = find.text('Hold for SOS');
      final point = tester.getCenter(button);
      await tester.tap(button);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(SnackBar), findsNothing);
      final short = await tester.startGesture(point);
      await tester.pump(const Duration(milliseconds: 1999));
      await short.up();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SnackBar), findsNothing);
      final moved = await tester.startGesture(point);
      await moved.moveBy(const Offset(0, 100));
      await tester.pump(const Duration(seconds: 3));
      await moved.up();
      expect(find.byType(SnackBar), findsNothing);
      final held = await tester.startGesture(point);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.textContaining('No SOS number'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await held.up();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets(
    'home mic tries voice first, falls back to overlay and reports rejection',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('granny_launcher/system');
      final calls = <String>[];
      var voiceAvailable = true;
      var overlayAvailable = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call.method);
        return call.method == 'startVoiceCommand'
            ? voiceAvailable
            : overlayAvailable;
      });
      final mic = find.byTooltip('Voice assistant');
      for (final width in [320.0, 412.0]) {
        for (final scale in kUiScales) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SizedBox(
                    width: width,
                    child: HomeTab(onAdminRequested: () {}),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Quick dial'), findsNothing);
          expect(find.text('Apps'), findsNothing);
          expect(tester.getSize(mic), const Size.square(72));
          final bounds = tester.getRect(mic);
          expect(
            tester.getRect(find.byType(SosButton)).right,
            lessThan(bounds.left),
          );
          expect(
            tester.getRect(find.byIcon(Icons.flashlight_off)).left,
            greaterThan(bounds.right),
          );
        }
      }
      await tester.tap(mic);
      await tester.pumpAndSettle();
      expect(calls, ['startVoiceCommand']);
      expect(find.byType(SnackBar), findsNothing);
      calls.clear();
      voiceAvailable = false;
      await tester.tap(mic);
      await tester.pumpAndSettle();
      expect(calls, ['startVoiceCommand', 'showAssistant']);
      expect(find.byType(SnackBar), findsNothing);
      calls.clear();
      overlayAvailable = false;
      await tester.tap(mic);
      await tester.pumpAndSettle();
      expect(calls, ['startVoiceCommand', 'showAssistant']);
      expect(find.text('The voice assistant is unavailable.'), findsOneWidget);
    },
  );

  testWidgets('home tiles and navigation adapt at all five scales', (
    tester,
  ) async {
    for (final width in [320.0, 412.0]) {
      for (final scale in kUiScales) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: SizedBox(
                  width: width - 24,
                  child: Column(
                    children: [
                      LauncherGrid(
                        children: [
                          for (var i = 0; i < 3; i++)
                            ContactCard(
                              contact: const AppContact(
                                id: '1',
                                name: 'A very long contact name',
                                phoneNumber: '123',
                              ),
                              onTap: () {},
                            ),
                          AppIconTile(
                            label: 'Long application name',
                            onTap: () {},
                          ),
                        ],
                      ),
                      LauncherTabs(
                        selected: 0,
                        select: (_) {},
                        messages: 2,
                        alerts: 1,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        for (final label in ['Home', 'Messages', 'Updates']) {
          final tab = find.ancestor(
            of: find.text(label),
            matching: find.byType(InkWell),
          );
          expect(tester.getSize(tab).width, closeTo((width - 24) / 3, 0.01));
        }
        expect(find.byType(CircleAvatar), findsNWidgets(3));
        expect(find.byType(ClipRSuperellipse), findsOneWidget);
        final cards = find.byType(ContactCard);
        final sameRow =
            tester.getTopLeft(cards.first).dy ==
            tester.getTopLeft(cards.last).dy;
        expect(sameRow, width == 412 && scale <= 1.2);
      }
    }
  });

  testWidgets('each preview opens its own app, never a reply popup', (
    tester,
  ) async {
    const channel = MethodChannel('granny_launcher/notif_control');
    const system = MethodChannel('granny_launcher/system');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    final now = DateTime.now();
    final today = now.millisecondsSinceEpoch;
    final yesterday = DateUtils.addDaysToDate(now, -1).millisecondsSinceEpoch;
    final earlier = DateUtils.addDaysToDate(now, -2).millisecondsSinceEpoch;
    final rows = [
      for (final (app, time) in [
        ('Chat', today),
        ('Messenger', today - 1),
        ('Mail', yesterday),
        ('Old', earlier),
      ])
        {
          ...entry('chat', app, time),
          'package': app,
          'app': app,
          'body': '$app preview',
          'key': '$app:1',
          'live': app != 'Old',
          'reply': true,
          if (time >= today - 1) 'number': '12345678',
        },
      {
        ...entry('alert', 'weather', today),
        'key': 'weather:1',
        'body': 'Update only',
      },
    ];
    messenger.setMockMethodCallHandler(
      const MethodChannel('installed_apps'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(system, (call) async {
      calls.add('${call.method}:${call.arguments['package']}');
      return true;
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'snapshot') {
        calls.add('${call.method}:${call.arguments['key']}');
      }
      if (call.method == 'open') {
        if (call.arguments['key'] == 'Messenger:1') {
          throw PlatformException(code: 'CANCELLED');
        }
        return call.arguments['key'] != 'Mail:1';
      }
      if (call.method == 'handled') {
        rows.removeWhere((row) => row['key'] == call.arguments['key']);
      }
      return {'connected': true, 'sms': true, 'calls': true, 'rows': rows};
    });
    final service = NotifService();
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NotifTab(service: service, messages: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Update only'), findsNothing);
    for (final app in ['Chat', 'Messenger', 'Mail', 'Old']) {
      final target = find.text('$app preview');
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    }
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Earlier'), findsOneWidget);
    expect(calls, [
      'open:Chat:1',
      'open:Messenger:1',
      'launchApp:Messenger',
      'open:Mail:1',
      'launchApp:Mail',
      'launchApp:Old',
    ]);
    expect(service.inbox!.messages.length, 3);
    await tester.tap(find.text('Mark as done').last);
    await tester.pumpAndSettle();
    expect(calls.last, 'handled:Old:1');
    expect(service.inbox!.messages.length, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NotifTab(service: service)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Updates'), findsNothing);
    expect(find.text('Update only'), findsOneWidget);
    expect(find.text('Chat preview'), findsNothing);
  });

  test(
    'weather uses coarse coordinates and rejects stale or invalid readings',
    () {
      expect(WeatherService.query(51.52673, -0.1689), {
        'latitude': '51.5',
        'longitude': '-0.2',
        'current': 'temperature_2m,weather_code,is_day',
      });
      final now = DateTime.utc(2026, 1, 1, 12);
      final snapshot = jsonEncode({
        'fetched': now.toIso8601String(),
        'temperature_2m': 12.8,
        'weather_code': 3,
        'is_day': 1,
      });
      expect(
        WeatherService.cached(
          snapshot,
          now.add(const Duration(hours: 1)),
        )?.celsius,
        13,
      );
      expect(
        WeatherService.cached(snapshot, now.add(const Duration(hours: 3))),
        isNull,
      );
      expect(WeatherService.cached('not json', now), isNull);
      expect(Weather.parse({'temperature_2m': null}, now), isNull);
    },
  );

  testWidgets(
    'weather never prompts and can reuse a reading when location fails',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'weather_snapshot': jsonEncode({
          'fetched': DateTime.now()
              .toUtc()
              .subtract(const Duration(hours: 1))
              .toIso8601String(),
          'temperature_2m': 16,
          'weather_code': 1,
          'is_day': 1,
        }),
      });
      final calls = <String>[];
      var granted = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'),
        (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'checkPermission' => granted ? 2 : 0,
            'isLocationServiceEnabled' => true,
            'getCurrentPosition' => throw PlatformException(
              code: 'LOCATION_UPDATE_FAILURE',
            ),
            _ => fail('Unexpected location request: ${call.method}'),
          };
        },
      );
      final weather = WeatherService();
      expect(await weather.load(), isNull);
      expect(calls, ['checkPermission']);
      granted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect((await weather.load())?.celsius, 16);
      expect(calls.last, 'getCurrentPosition');
    },
  );

  testWidgets('weather is optional and fits beside the date at XL', (
    tester,
  ) async {
    final now = DateTime.now();
    for (final reading in [Weather(-12, 71, true, now), null]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
              child: SizedBox(
                width: 288,
                child: DateAndWeather(date: now, weather: reading),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byIcon(Icons.ac_unit),
        reading == null ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('-12°C'),
        reading == null ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets(
    'Call targets only the tapped notification and never opens Phone',
    (tester) async {
      const channel = MethodChannel('granny_launcher/notif_control');
      final numbers = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'snapshot') return {'rows': []};
        expect(call.method, 'call');
        numbers.add(call.arguments['number'] as String);
        return numbers.length == 1;
      });
      final service = NotifService();
      addTearDown(service.dispose);
      final entries = [
        InboxEntry({...entry('sms', 'sms', 4), 'number': '+12025550123'}),
        InboxEntry({...entry('call', 'call', 3), 'number': '2025550124'}),
        InboxEntry({...entry('chat', 'chat', 2), 'number': 'unknown'}),
        InboxEntry({...entry('call', 'private', 1), 'package': 'dialer'}),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotifTile(entries: entries, service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Call'), findsNWidgets(2));
      expect(find.text('Open phone'), findsNothing);
      await tester.tap(find.text('Call').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Call').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not place the call'), findsOneWidget);
      expect(await service.act(entries.last, 'call'), isFalse);
      expect(await service.act(entries.last, 'open'), isFalse);
      expect(numbers, ['2025550124', '+12025550123']);
    },
  );

  testWidgets('Empty and disconnected inboxes have no header or shortcut', (
    tester,
  ) async {
    const channel = MethodChannel('granny_launcher/notif_control');
    var connected = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => {
        'connected': connected,
        'rows': [],
        'calls': true,
        'sms': true,
      },
    );
    final service = NotifService();
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NotifTab(service: service, messages: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('notification access'), findsOneWidget);
    expect(find.text('Phone'), findsNothing);
    expect(find.text('Messages'), findsNothing);
    connected = true;
    await service.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('all caught up'), findsOneWidget);
    expect(find.text('Phone'), findsNothing);
    expect(find.text('Call'), findsNothing);
  });
}
