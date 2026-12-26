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
import '../main.dart' show backgroundImageNotifier;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _homeTabKey = GlobalKey<HomeTabState>();
  final _inbox = NotifService();
  final _battery = Battery();
  final _timers = <Timer>[];
  late final StreamSubscription<BatteryState> _batteryChanges;
  int _currentPage = 0;
  int _missedCalls = 0;
  int _unreadSms = 0;
  int? _batteryLevel;
  BatteryState _batteryState = BatteryState.unknown;
  DateTime _now = DateTime.now();
  String? _activeCallType;
  int _homeTapCount = 0;
  DateTime? _firstHomeTap;

  @override
  void initState() {
    super.initState();
    _fetchBattery();
    _timers.addAll([
      Timer.periodic(
        const Duration(seconds: 30),
        (_) => setState(() => _now = DateTime.now()),
      ),
      Timer.periodic(const Duration(minutes: 1), (_) {
        _fetchBattery();
        _refreshCounts();
      }),
      Timer.periodic(const Duration(seconds: 2), (_) => _fetchCallState()),
    ]);
    _batteryChanges = _battery.onBatteryStateChanged.listen((s) {
      if (mounted) setState(() => _batteryState = s);
    });
    CommunicationService.requestPermissions().then((_) => _refreshCounts());
  }

  Future<void> _fetchCallState() async {
    final state = await CommunicationService.getCallState();
    if (mounted && state != _activeCallType) {
      setState(() => _activeCallType = state);
    }
  }

  Future<void> _refreshCounts() async {
    if (!mounted) return;
    _inbox.refresh();
    final counts = await CommunicationService.getCounts();
    if (!mounted) return;
    setState(() {
      _missedCalls = counts.missedCalls;
      _unreadSms = counts.unreadSms;
    });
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

  void _select(int page) {
    setState(() => _currentPage = page);
    if (page != 0) {
      _inbox.refresh();
      return;
    }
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

  Future<void> _showPinOverlay() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AdminOverlay(),
        fullscreenDialog: true,
      ),
    );
    _homeTabKey.currentState?.reload();
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _batteryChanges.cancel();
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
          Text(
            local.formatMediumDate(_now),
            style: const TextStyle(fontSize: 18, color: Colors.white70),
          ),
          if (_missedCalls + _unreadSms > 0)
            Wrap(
              spacing: 8,
              children: [
                if (_missedCalls > 0)
                  TextButton.icon(
                    onPressed: () => _shortcut(phone: true),
                    icon: const Icon(Icons.phone_missed),
                    label: Text('Missed: $_missedCalls'),
                  ),
                if (_unreadSms > 0)
                  TextButton.icon(
                    onPressed: () => _shortcut(phone: false),
                    icon: const Icon(Icons.sms_outlined),
                    label: Text('SMS: $_unreadSms'),
                  ),
              ],
            ),
        ],
      ),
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
    const labels = ['Home', 'Messages', 'Notifications'];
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
              flex: [8, 11, 14][i],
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
