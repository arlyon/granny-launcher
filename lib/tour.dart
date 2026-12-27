import 'dart:js_interop';
import 'package:flutter/material.dart';
import 'main.dart' show GrannyLauncherApp;
import 'services/preview_device.dart';

@JS('connectTour')
external void connectTour(JSFunction navigate);
@JS('showChapter')
external void showChapter(String chapter);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final device = PreviewDevice((chapter) => showChapter(chapter));
  preview = device;
  await device.initialize();
  runApp(const GrannyLauncherApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    connectTour(((JSString value) => device.navigate(value.toDart)).toJS);
  });
}
