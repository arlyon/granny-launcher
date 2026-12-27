import 'dart:js_interop';
import 'package:flutter/material.dart';
import 'main.dart' show kUiScales;
import 'models/app_contact.dart';
import 'services/weather_service.dart';
import 'ui/admin_overlay.dart';
import 'ui/home_screen.dart';
import 'ui/home_tab.dart';
import 'ui/widgets/contact_card.dart';
import 'ui/widgets/sos_button.dart';

@JS('connectTour')
external void connectTour(JSFunction navigate);
@JS('showChapter')
external void showChapter(String chapter);

void main() => runApp(const Tour());

class Tour extends StatefulWidget {
  const Tour({super.key});
  @override
  State<Tour> createState() => _TourState();
}

class _TourState extends State<Tour> {
  static const tabs = ['home', 'messages', 'updates'];
  static const settings = {
    'appearance': ('Appearance', Icons.text_fields),
    'church': ('Church mode', Icons.notifications_off_outlined),
    'contacts': ('Contacts', Icons.people_outline),
    'apps': ('Apps', Icons.apps),
    'sos': ('Emergency SOS', Icons.sos),
  };
  static const apps = {
    'Camera': (Icons.camera_alt, Colors.lightBlue),
    'Photos': (Icons.local_florist, Colors.amber),
    'Maps': (Icons.location_pin, Colors.greenAccent),
    'Phone': (Icons.phone, Colors.lightGreen),
    'Radio': (Icons.radio, Colors.deepOrangeAccent),
    'Clock': (Icons.schedule, Colors.blueAccent),
  };
  final messenger = GlobalKey<ScaffoldMessengerState>();
  final now = DateTime.now();
  String page = 'home';
  String person = 'Sarah';
  int scale = 2;
  bool torch = false, quiet = false, unlocked = false;
  final taps = Stopwatch();
  int count = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      connectTour(((JSString value) => visit(value.toDart)).toJS);
    });
  }

  void visit(String target) {
    messenger.currentState?.clearSnackBars();
    count = 0;
    if (target == 'home' || target == 'lock') unlocked = false;
    if (!unlocked && ['settings', 'appearance', 'church'].contains(target)) {
      pending = target;
      target = 'lock';
    } else {
      pending = 'settings';
    }
    setState(() => page = target);
    showChapter(page);
  }

  String pending = 'settings';

  void select(int index) {
    if (index == 0 && page == 'home') {
      if (count == 0 || taps.elapsedMilliseconds > 5000) {
        taps
          ..reset()
          ..start();
        count = 0;
      }
      if (++count == 10) visit('lock');
      return;
    }
    visit(tabs[index]);
  }

  void simulate(String action) {
    messenger.currentState!
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Demo only · $action')));
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messenger,
    theme: ThemeData(
      scaffoldBackgroundColor: const Color(0xff080b10),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xff9dccff),
        surface: Color(0xff171d25),
        onSurface: Color(0xfff2f5fa),
      ),
      textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 18)),
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(kUiScales[scale])),
      child: child!,
    ),
    home: switch (page) {
      'lock' => AdminOverlay(
        onClose: () => visit('home'),
        onUnlocked: () {
          unlocked = true;
          visit(pending);
        },
      ),
      'settings' => detail('Admin Settings', [
        for (final entry in settings.entries)
          ListTile(
            leading: Icon(entry.value.$2),
            title: Text(entry.value.$1),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => visit(entry.key),
          ),
      ]),
      'appearance' => detail('Appearance', [
        const ListTile(title: Text('Text size')),
        for (final (i, size) in ['XS', 'S', 'M', 'L', 'XL'].indexed)
          ListTile(
            title: Text(size),
            selected: scale == i,
            trailing: scale == i ? const Icon(Icons.check) : null,
            onTap: () => setState(() => scale = i),
          ),
      ], back: 'settings'),
      'church' => detail('Church mode', [
        SwitchListTile(
          title: const Text('Quiet at St Mary’s'),
          subtitle: const Text('Sample location · no location access'),
          value: quiet,
          onChanged: (v) => setState(() => quiet = v),
        ),
      ], back: 'settings'),
      'contacts' => detail(person, [
        ListTile(
          leading: const Icon(Icons.call),
          title: Text('Call $person'),
          onTap: () => simulate('Calling $person'),
        ),
      ]),
      _ => launcher(),
    },
  );

  Widget detail(String title, List<Widget> items, {String back = 'home'}) =>
      Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: Icon(back == 'home' ? Icons.close : Icons.arrow_back),
            tooltip: 'Back',
            onPressed: () => visit(back),
          ),
          title: Text(title),
        ),
        body: ListView(children: items),
      );

  Widget launcher() {
    final index = tabs.contains(page) ? tabs.indexOf(page) : 0;
    final messages = index == 1;
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${now.hour}:${now.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            fontSize: 42,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                    const Icon(Icons.battery_full),
                    const Text('92%'),
                  ],
                ),
                DateAndWeather(date: now, weather: Weather(18, 0, true, now)),
              ],
            ),
          ),
          Expanded(
            child: index == 0
                ? home()
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      Text(
                        messages ? 'Messages' : 'Updates',
                        style: const TextStyle(fontSize: 28),
                      ),
                      for (final (name, text)
                          in messages
                              ? [
                                  ('Sarah', 'Tea at four?'),
                                  ('James', 'Missed call'),
                                ]
                              : [
                                  ('Calendar', 'Dentist tomorrow at 10:30'),
                                  ('Weather', 'Clear this afternoon'),
                                ])
                        Card(
                          child: ListTile(
                            title: Text(name),
                            subtitle: Text(text),
                            onTap: () => simulate('Opening $name'),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: LauncherTabs(
        selected: index,
        messages: 2,
        alerts: 2,
        select: select,
      ),
    );
  }

  Widget home() => Column(
    children: [
      Expanded(
        child: ListView(
          key: ValueKey(page),
          padding: const EdgeInsets.all(12),
          children: [
            if (page == 'sos')
              const ListTile(
                leading: Icon(Icons.sos),
                title: Text('Try a two-second hold'),
                subtitle: Text(
                  'Release early to cancel. No one will be contacted.',
                ),
              ),
            if (page != 'apps') ...[
              const Text('Quick dial'),
              const SizedBox(height: 8),
              LauncherGrid(
                children: [
                  for (final name in ['Sarah', 'James', 'Louise'])
                    ContactCard(
                      contact: AppContact(
                        id: name,
                        name: name,
                        phoneNumber: '',
                      ),
                      onTap: () {
                        person = name;
                        visit('contacts');
                      },
                    ),
                ],
              ),
              const SizedBox(height: 20),
            ],
            const Text('Apps'),
            const SizedBox(height: 8),
            LauncherGrid(
              children: [
                for (final app in apps.entries)
                  InkWell(
                    onTap: () {
                      visit('apps');
                      simulate('Opening ${app.key}');
                    },
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 30,
                          backgroundColor: app.value.$2,
                          child: Icon(
                            app.value.$1,
                            size: 34,
                            color: const Color(0xff102031),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(app.key),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: SosButton(
                sosNumber: null,
                onDemoHold: () {
                  visit('sos');
                  simulate('No call or text sent');
                },
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filled(
              tooltip: 'Voice assistant',
              onPressed: () => simulate('Voice assistant'),
              icon: const Icon(Icons.mic_rounded),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Torch',
              onPressed: () => setState(() => torch = !torch),
              icon: Icon(torch ? Icons.flashlight_on : Icons.flashlight_off),
            ),
          ],
        ),
      ),
    ],
  );
}
