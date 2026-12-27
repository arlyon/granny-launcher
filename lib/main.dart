import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'services/church_mode_service.dart';
import 'services/update_service.dart';
import 'services/preview_device.dart';
import 'ui/home_screen.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await UpdateService().checkForUpdates();
      return true;
    } catch (e) {
      return false;
    }
  });
}

/// The 5 available UI scale steps (applied as textScaleFactor).
const kUiScales = [0.70, 0.85, 1.00, 1.20, 1.40];
const _kUiScaleKey = 'ui_scale_index';

/// Global notifier so AdminOverlay can change the scale and have it
/// take effect immediately without a restart.
final uiScaleNotifier = ValueNotifier<int>(2);

/// Global notifier for the background image path.
final backgroundImageNotifier = ValueNotifier<String?>(null);

const _kBackgroundImageKey = 'background_image_path';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  final prefs = await SharedPreferences.getInstance();
  uiScaleNotifier.value = prefs.getInt(_kUiScaleKey) ?? 2;
  backgroundImageNotifier.value = prefs.getString(_kBackgroundImageKey);

  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(
    'update-check-task',
    'checkUpdates',
    frequency: const Duration(hours: 12),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );

  runApp(const GrannyLauncherApp());
  unawaited(ChurchModeService.instance.initialize());
}

class GrannyLauncherApp extends StatelessWidget {
  const GrannyLauncherApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: uiScaleNotifier,
      builder: (context, scaleIndex, _) {
        return MaterialApp(
          title: 'Granny Launcher',
          scaffoldMessengerKey: preview?.messenger,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            scaffoldBackgroundColor: const Color(0xFF080B10),
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF9DCCFF),
              onPrimary: Color(0xFF092440),
              surface: Color(0xFF171D25),
              onSurface: Color(0xFFF2F5FA),
            ),
            textTheme: const TextTheme(
              bodyLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
              bodyMedium: TextStyle(fontSize: 18),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF9DCCFF),
                foregroundColor: const Color(0xFF092440),
                textStyle: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
                minimumSize: const Size(64, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          // Override textScaler so our setting fully replaces the system
          // font-size preference — prevents HiDPI blowup.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(kUiScales[scaleIndex])),
            child: child!,
          ),
          home: const HomeScreen(),
          themeMode: ThemeMode.dark,
        );
      },
    );
  }
}
