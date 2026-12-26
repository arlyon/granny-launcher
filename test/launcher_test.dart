import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granny_launcher/main.dart';
import 'package:granny_launcher/models/app_contact.dart';
import 'package:granny_launcher/services/notif_service.dart';
import 'package:granny_launcher/ui/home_screen.dart';
import 'package:granny_launcher/ui/home_tab.dart';
import 'package:granny_launcher/ui/notif_tab.dart';
import 'package:granny_launcher/ui/widgets/app_icon_tile.dart';
import 'package:granny_launcher/ui/widgets/contact_card.dart';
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

  testWidgets('home mic invokes only the assistant and reports rejection', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('granny_launcher/system');
    final calls = <String>[];
    var available = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      return available;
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
    expect(calls, ['showAssistant']);
    expect(find.byType(SnackBar), findsNothing);
    available = false;
    await tester.tap(mic);
    await tester.pumpAndSettle();
    expect(calls, ['showAssistant', 'showAssistant']);
    expect(find.text('The voice assistant is unavailable.'), findsOneWidget);
  });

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
        final cards = find.byType(ContactCard);
        final sameRow =
            tester.getTopLeft(cards.first).dy ==
            tester.getTopLeft(cards.last).dy;
        expect(sameRow, width == 412 && scale <= 1.2);
      }
    }
  });

  testWidgets('Phone stays available with an empty or disconnected inbox', (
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
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotifTab(service: service, onPhone: () => taps++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('notification access'), findsOneWidget);
    await tester.tap(find.text('Phone'));
    connected = true;
    await service.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('all caught up'), findsOneWidget);
    await tester.tap(find.text('Phone'));
    expect(taps, 2);
  });
}
