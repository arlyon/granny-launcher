import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granny_launcher/main.dart';
import 'package:granny_launcher/services/preview_device.dart';
import 'package:granny_launcher/ui/admin/contact_picker.dart';
import 'package:granny_launcher/ui/admin_overlay.dart';
import 'package:granny_launcher/ui/home_tab.dart';
import 'package:granny_launcher/ui/notif_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'guide uses launcher tabs, PIN and contact picker in both directions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final chapters = <String>[];
      final device = PreviewDevice(chapters.add);
      preview = device;
      addTearDown(() => preview = null);
      await tester.pumpWidget(const GrannyLauncherApp());
      await tester.pumpAndSettle();
      expect(find.byType(HomeTab), findsOneWidget);
      device.navigate('messages');
      await tester.pumpAndSettle();
      expect(find.byType(NotifTab), findsOneWidget);
      await tester.tap(find.text('Updates').last);
      await tester.pumpAndSettle();
      expect(chapters.last, 'updates');
      device.navigate('manage-contacts');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AdminOverlay), findsOneWidget);
      expect(chapters.last, 'lock');
      await tester.enterText(find.byType(EditableText), '1996');
      await tester.pumpAndSettle();
      expect(chapters.last, 'manage-contacts');
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.byType(ContactPickerPage), findsOneWidget);
      await tester.tap(find.text('Amelia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      device.navigate('home');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(HomeTab),
          matching: find.text('Amelia'),
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
