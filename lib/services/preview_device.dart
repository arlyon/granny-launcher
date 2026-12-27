import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:installed_apps/app_info.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'storage_service.dart';

/// Installed only by the web entry point, before the launcher starts.
PreviewDevice? preview;

class PreviewDevice {
  PreviewDevice(this._show);
  final ValueChanged<String> _show;
  String currentChapter = 'home';
  bool get inAdmin => !const [
    'home',
    'messages',
    'updates',
    'apps',
    'contacts',
    'sos',
  ].contains(currentChapter);
  void chapter(String id) {
    currentChapter = id;
    _show(id);
  }

  late ValueChanged<String> navigate;
  final messenger = GlobalKey<ScaffoldMessengerState>();
  final apps = <String, AppInfo>{};
  final contacts = <String, Contact>{
    for (final (i, name) in [
      'Sarah',
      'James',
      'Louise',
      'David',
      'Amelia',
      'Eva',
      'Peter',
    ].indexed)
      name: Contact(
        id: name,
        displayName: name,
        phones: [Phone(number: '202555010$i')],
      ),
  };
  final rows = <Map<String, Object>>[];

  void simulate(String action) {
    messenger.currentState!
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Demo only · $action')));
  }

  Future<void> initialize() async {
    // Use the same stores and mutations, isolated from persistent browser data.
    SharedPreferencesStorePlatform.instance =
        InMemorySharedPreferencesStore.empty();
    final store = StorageService();
    await store.setPinnedContactIds(contacts.keys.take(3).toList());
    await store.setSosNumber('2025550100');
    const icons = {
      'Camera': (Icons.camera_alt, Colors.lightBlue),
      'Photos': (Icons.local_florist, Colors.amber),
      'Maps': (Icons.location_pin, Colors.greenAccent),
      'Phone': (Icons.phone, Colors.lightGreen),
      'Radio': (Icons.radio, Colors.deepOrangeAccent),
      'Clock': (Icons.schedule, Colors.blueAccent),
      'Calendar': (Icons.calendar_today, Colors.cyan),
      'Weather': (Icons.wb_sunny, Colors.orange),
    };
    for (final item in icons.entries) {
      final (icon, color) = item.value;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawCircle(const Offset(60, 60), 60, Paint()..color = color);
      final painter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            fontSize: 68,
            color: const Color(0xff102031),
          ),
        ),
      )..layout();
      painter.paint(
        canvas,
        Offset(60 - painter.width / 2, 60 - painter.height / 2),
      );
      painter.dispose();
      final picture = recorder.endRecording();
      final image = await picture.toImage(120, 120);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      apps[item.key] = AppInfo.create({
        'name': item.key,
        'package_name': item.key,
        'icon': bytes?.buffer.asUint8List(),
      });
    }
    await store.setPinnedAppPackages(apps.keys.take(6).toList());
    for (final (kind, title, body, app) in [
      ('sms', 'Sarah', 'Tea at four?', 'Messages'),
      ('call', 'James', 'Missed call', 'Phone'),
      ('alert', 'Calendar', 'Dentist tomorrow at 10:30', 'Calendar'),
      ('alert', 'Weather', 'Clear this afternoon', 'Weather'),
    ]) {
      rows.add({
        'kind': kind,
        'thread': title,
        'app': app,
        'title': title,
        'body': body,
        'package': app,
        'dismiss': true,
        'number': contacts[title]?.phones.first.number ?? '',
        'time':
            DateTime.now().millisecondsSinceEpoch - 60000 * (rows.length + 1),
      });
    }
  }
}
