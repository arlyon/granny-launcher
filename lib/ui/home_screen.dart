import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'home_tab.dart';
import 'notif_tab.dart';
import 'admin_overlay.dart';
import '../models/quick_action_intent.dart';
import '../services/communication_service.dart';
import '../services/notif_service.dart';
import '../services/storage_service.dart';
import '../services/weather_service.dart';
import '../services/preview_device.dart';
import '../main.dart' show backgroundImageNotifier;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _homeTabKey = GlobalKey<HomeTabState>();
  late final _inbox = NotifService(openSmsInbox: () => _shortcut(phone: false));
  final _battery = Battery();
  final _timers = <Timer>[];
  StreamSubscription<BatteryState>? _batteryChanges;
  static const _tabs = ['home', 'messages', 'updates'];
  final _admin = GlobalKey<AdminOverlayState>();
  int _currentPage = 0;
  final _weatherService = WeatherService();
  AppLifecycleListener? _lifecycle;
  Weather? _weather;
  bool _checkingWeather = false;
  DateTime? _nextWeatherCheck;
  int? _batteryLevel;
  BatteryState _batteryState = BatteryState.unknown;
  DateTime _now = DateTime.now();
  String? _activeCallType;
  int _homeTapCount = 0;
  DateTime? _firstHomeTap;

  @override
  void initState() {
    super.initState();
    if (preview case final device?) {
      device.navigate = _navigate;
      _batteryLevel = 92;
      _weather = Weather(18, 0, true, _now);
      _timers.add(
        Timer.periodic(
          const Duration(seconds: 30),
          (_) => setState(() => _now = DateTime.now()),
        ),
      );
      return;
    }
    _fetchBattery();
    _timers.addAll([
      Timer.periodic(
        const Duration(seconds: 30),
        (_) => setState(() => _now = DateTime.now()),
      ),
      Timer.periodic(const Duration(minutes: 1), (_) {
        _fetchBattery();
        _inbox.refresh();
        _refreshWeather();
      }),
      Timer.periodic(const Duration(seconds: 2), (_) => _fetchCallState()),
    ]);
    _batteryChanges = _battery.onBatteryStateChanged.listen((s) {
      if (mounted) setState(() => _batteryState = s);
    });
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _nextWeatherCheck = null;
        _refreshWeather();
      },
    );
    CommunicationService.requestPermissions().then((_) {
      if (!mounted) return;
      _inbox.refresh();
      _nextWeatherCheck = null;
      _refreshWeather();
    });
  }

  Future<void> _fetchCallState() async {
    final state = await CommunicationService.getCallState();
    if (mounted && state != _activeCallType) {
      setState(() => _activeCallType = state);
    }
  }

  Future<void> _refreshWeather() async {
    if (preview != null) return;
    final now = DateTime.now();
    if (_checkingWeather ||
        _currentPage != 0 ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        (_nextWeatherCheck?.isAfter(now) ?? false)) {
      return;
    }
    _checkingWeather = true;
    try {
      final reading = await _weatherService.load();
      if (!mounted) return;
      final due = reading?.fetched.add(WeatherService.interval);
      _nextWeatherCheck = due != null && due.isAfter(now)
          ? due
          : now.add(WeatherService.interval);
      setState(() {
        _now = DateTime.now();
        _weather = reading;
      });
    } finally {
      _checkingWeather = false;
    }
  }

  Future<void> _fetchBattery() async {
    final level = await _battery.batteryLevel;
    final state = await _battery.batteryState;
    if (!mounted) return;
    setState(() {
      _batteryLevel = level;
      _batteryState = state;
    });
  }

  Future<void> _shortcut({required bool phone}) async {
    if (preview case final device?) {
      return device.simulate(phone ? 'Phone' : 'Messages');
    }
    final store = StorageService();
    final cfg =
        QuickActionIntent.tryParse(
          await (phone ? store.getPhoneIntent() : store.getSmsIntent()),
        ) ??
        (phone
            ? const QuickActionIntent(action: 'android.intent.action.DIAL')
            : QuickActionIntent.messagesApp);
    try {
      await AndroidIntent(
        action: cfg.action,
        category: cfg.category,
        type: cfg.type,
        data: cfg.data,
        package: cfg.package,
        flags: cfg.flags ?? [0x10000000, 0x00200000],
      ).launch();
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open this shortcut. Check settings.'),
          ),
        );
      }
    }
  }

  void _navigate(String chapter) {
    final tab = _tabs.indexOf(chapter);
    if (tab < 0 && !['contacts', 'apps', 'sos'].contains(chapter)) {
      final admin = _admin.currentState;
      if (admin == null) {
        _showPinOverlay(chapter);
      } else {
        admin.navigate(chapter);
      }
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    _firstHomeTap = null;
    setState(() => _currentPage = tab < 0 ? 0 : tab);
    preview!.chapter(chapter);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _homeTabKey.currentState?.reveal(chapter),
    );
  }

  void _select(int page) {
    if (preview?.currentChapter != _tabs[page]) preview?.chapter(_tabs[page]);
    setState(() => _currentPage = page);
    if (page != 0) {
      _inbox.refresh();
      return;
    }
    _refreshWeather();
    final now = DateTime.now();
    if (_firstHomeTap == null ||
        now.difference(_firstHomeTap!) > const Duration(seconds: 5)) {
      _firstHomeTap = now;
      _homeTapCount = 0;
    }
    if (++_homeTapCount >= 10) {
      _firstHomeTap = null;
      _showPinOverlay();
    }
  }

  Future<void> _showPinOverlay([String chapter = 'lock']) async {
    if (preview != null) setState(() => _currentPage = 0);
    preview?.chapter('lock');
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdminOverlay(key: _admin, initialChapter: chapter),
        fullscreenDialog: true,
      ),
    );
    if (!mounted) return;
    _homeTabKey.currentState?.reload();
    if (preview != null &&
        ModalRoute.of(context)?.isCurrent == true &&
        _currentPage == 0 &&
        preview!.inAdmin) {
      preview!.chapter('home');
    }
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _lifecycle?.dispose();
    _batteryChanges?.cancel();
    _inbox.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: Scaffold(
      body: ValueListenableBuilder<String?>(
        valueListenable: backgroundImageNotifier,
        builder: (context, path, child) {
          final photo = path == null ? null : File(path);
          return Stack(
            fit: StackFit.expand,
            children: [
              if (photo != null && photo.existsSync())
                Image.file(
                  photo,
                  fit: BoxFit.cover,
                  color: const Color(0xC0080B10),
                  colorBlendMode: BlendMode.srcOver,
                ),
              child!,
              if (_activeCallType != null) _buildCallOverlay(),
            ],
          );
        },
        child: SafeArea(
          child: Column(
            children: [
              if (_currentPage == 0) _status(),
              Expanded(
                child: IndexedStack(
                  index: _currentPage,
                  children: [
                    HomeTab(
                      key: _homeTabKey,
                      onAdminRequested: _showPinOverlay,
                    ),
                    NotifTab(
                      service: _inbox,
                      onPhone: () => _shortcut(phone: true),
                    ),
                    NotifTab(service: _inbox),
                  ],
                ),
              ),
              ListenableBuilder(
                listenable: _inbox,
                builder: (_, _) => LauncherTabs(
                  selected: _currentPage,
                  select: _select,
                  messages: _inbox.inbox?.messages.length ?? 0,
                  alerts: _inbox.inbox?.alerts.length ?? 0,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildCallOverlay() => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.phone_in_talk,
              color: Theme.of(context).colorScheme.primary,
              size: 80,
            ),
            const SizedBox(height: 20),
            const Text('You’re on a call', style: TextStyle(fontSize: 30)),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: CommunicationService.returnToCall,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 80),
              ),
              child: const Text('Back to call', style: TextStyle(fontSize: 24)),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _status() {
    final level = _batteryLevel;
    final charging =
        _batteryState == BatteryState.charging ||
        _batteryState == BatteryState.full;
    final low = !charging && level != null && level <= 20;
    final color = charging
        ? Colors.greenAccent
        : low
        ? const Color(0xFFFF8989)
        : Colors.white70;
    final local = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      local.formatTimeOfDay(TimeOfDay.fromDateTime(_now)),
                      style: const TextStyle(
                        fontSize: 42,
                        fontWeight: FontWeight.w500,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                charging
                    ? Icons.battery_charging_full
                    : low
                    ? Icons.battery_alert
                    : Icons.battery_full,
                color: color,
              ),
              Text(
                level == null ? '—' : '$level%',
                style: TextStyle(fontSize: 18, color: color),
              ),
            ],
          ),
          DateAndWeather(date: _now, weather: _weather),
        ],
      ),
    );
  }
}

class DateAndWeather extends StatelessWidget {
  const DateAndWeather({super.key, required this.date, required this.weather});
  final DateTime date;
  final Weather? weather;

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    const style = TextStyle(fontSize: 18, color: Colors.white70);
    final reading = weather;
    final label = Text(local.formatMediumDate(date), style: style);
    if (reading == null || !reading.usableAt(date)) return label;
    final (icon, condition) = switch (reading.code) {
      0 || 1 => (
        reading.daytime ? Icons.wb_sunny_outlined : Icons.nightlight_outlined,
        'Clear',
      ),
      2 => (
        reading.daytime ? Icons.wb_cloudy_outlined : Icons.cloud_outlined,
        'Partly cloudy',
      ),
      3 => (Icons.cloud_outlined, 'Overcast'),
      45 || 48 => (Icons.foggy, 'Fog'),
      >= 71 && <= 77 || 85 || 86 => (Icons.ac_unit, 'Snow'),
      >= 95 => (Icons.thunderstorm_outlined, 'Thunderstorms'),
      _ => (Icons.umbrella_outlined, 'Rain'),
    };
    final time = local.formatTimeOfDay(
      TimeOfDay.fromDateTime(reading.fetched.toLocal()),
    );
    return Row(
      children: [
        Expanded(child: label),
        const SizedBox(width: 8),
        Tooltip(
          message: '$condition · $time · Open-Meteo',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 22,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text('${reading.celsius}°C', style: style),
            ],
          ),
        ),
      ],
    );
  }
}

class LauncherTabs extends StatelessWidget {
  final int selected, messages, alerts;
  final ValueChanged<int> select;
  const LauncherTabs({
    super.key,
    required this.selected,
    required this.select,
    required this.messages,
    required this.alerts,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const labels = ['Home', 'Messages', 'Updates'];
    const icons = [
      Icons.home_rounded,
      Icons.chat_bubble_outline,
      Icons.notifications_none,
    ];
    return Material(
      color: colors.surface,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: selected == i,
                button: true,
                child: InkWell(
                  onTap: () => select(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 12,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Badge(
                          isLabelVisible: i == 1
                              ? messages > 0
                              : i == 2 && alerts > 0,
                          backgroundColor: colors.primary,
                          textColor: colors.onPrimary,
                          label: i == 1 ? Text('$messages') : null,
                          child: Icon(
                            icons[i],
                            size: 30,
                            color: selected == i
                                ? colors.primary
                                : Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            labels[i],
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: selected == i
                                  ? colors.primary
                                  : Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
