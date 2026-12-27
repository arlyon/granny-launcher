import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:torch_light/torch_light.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/app_contact.dart';
import '../models/pinned_app.dart';
import '../services/contacts_service.dart';
import '../services/app_service.dart';
import '../services/storage_service.dart';
import '../services/preview_device.dart';
import 'widgets/contact_card.dart';
import 'widgets/app_icon_tile.dart';
import 'widgets/sos_button.dart';

class LauncherGrid extends StatelessWidget {
  const LauncherGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns =
          width >= 320 &&
              width >= 16 + MediaQuery.textScalerOf(context).scale(300)
          ? 3
          : 2;
      return Wrap(
        spacing: 8,
        runSpacing: 12,
        children: [
          for (final tile in children)
            SizedBox(width: (width - 8 * (columns - 1)) / columns, child: tile),
        ],
      );
    },
  );
}

class HomeTab extends StatefulWidget {
  final VoidCallback onAdminRequested;

  const HomeTab({super.key, required this.onAdminRequested});

  @override
  State<HomeTab> createState() => HomeTabState();
}

class HomeTabState extends State<HomeTab> {
  final _contactsService = ContactsService();
  final _appService = AppService();
  final _storage = StorageService();

  // Cached across reloads so we can render immediately on next open
  static List<AppContact>? _cachedContacts;
  static List<PinnedApp>? _cachedApps;
  static String? _cachedSosNumber;

  List<AppContact> _contacts = [];
  List<PinnedApp> _apps = [];
  String? _sosNumber;
  bool _loading = true;
  bool _torchOn = false;
  final _appsAnchor = GlobalKey();
  final _contactsAnchor = GlobalKey();

  void reveal(String chapter) {
    final anchor = chapter == 'apps' ? _appsAnchor : _contactsAnchor;
    if (anchor.currentContext case final target?) {
      Scrollable.ensureVisible(target);
    }
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    // Render immediately from cache if available, skipping the loading spinner
    if (_cachedContacts != null && mounted) {
      setState(() {
        _contacts = _cachedContacts!;
        _apps = _cachedApps!;
        _sosNumber = _cachedSosNumber;
        _loading = false;
      });
    } else if (mounted) {
      setState(() => _loading = true);
    }

    // Fetch fresh data (in background if cache was available)
    final results = await Future.wait([
      _contactsService.getPinnedContacts(),
      _appService.getPinnedApps(),
      _storage.getSosNumber(),
    ]);
    final contacts = results[0] as List<AppContact>;
    final apps = results[1] as List<PinnedApp>;
    final sos = results[2] as String?;

    _cachedContacts = contacts;
    _cachedApps = apps;
    _cachedSosNumber = sos;

    if (mounted) {
      final same =
          !_loading &&
          sos == _sosNumber &&
          contacts.length == _contacts.length &&
          apps.length == _apps.length &&
          List.generate(
            contacts.length,
            (i) => contacts[i].phoneNumber == _contacts[i].phoneNumber,
          ).every((b) => b) &&
          List.generate(
            apps.length,
            (i) => apps[i].packageName == _apps[i].packageName,
          ).every((b) => b);

      if (!same) {
        setState(() {
          _contacts = contacts;
          _apps = apps;
          _sosNumber = sos;
          _loading = false;
        });
      }
    }
  }

  Future<void> _callContact(AppContact contact) async {
    if (preview case final device?) {
      device.chapter('contacts');
      return device.simulate('Calling ${contact.name}');
    }
    final uri = Uri.parse('tel:${contact.phoneNumber}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  static const _systemChannel = MethodChannel('granny_launcher/system');

  Future<void> _launchApp(PinnedApp app) async {
    if (preview case final device?) {
      device.chapter('apps');
      return device.simulate('Opening ${app.label}');
    }
    await _systemChannel.invokeMethod('launchApp', {
      'package': app.packageName,
    });
  }

  Future<void> _showAssistant() async {
    if (preview case final device?) return device.simulate('Voice assistant');
    for (final method in const ['startVoiceCommand', 'showAssistant']) {
      try {
        if (await _systemChannel.invokeMethod<bool>(method) == true) return;
      } on PlatformException {
        // Kiosk policy can block the voice activity but allow the overlay.
      }
      if (!mounted) return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('The voice assistant is unavailable.')),
    );
  }

  Future<void> _toggleTorch() async {
    if (preview != null) return setState(() => _torchOn = !_torchOn);
    try {
      if (_torchOn) {
        await TorchLight.disableTorch();
      } else {
        await TorchLight.enableTorch();
      }
      setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeader('Quick dial'),
                const SizedBox(height: 8),
                _buildContactGrid(),
                const SizedBox(height: 20),
                _sectionHeader('Apps'),
                const SizedBox(height: 8),
                _buildAppGrid(),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
        _buildHomeActions(),
      ],
    );
  }

  Widget _sectionHeader(String title) {
    return Text(
      title,
      key: title == 'Apps' ? _appsAnchor : _contactsAnchor,
      style: const TextStyle(
        color: Color(0xFFBDCAD8),
        fontSize: 18,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  Widget _buildContactGrid() {
    if (_contacts.isEmpty) {
      return _emptyState('No contacts yet.\nTap Home 10 times for settings.');
    }

    return LauncherGrid(
      children: _contacts
          .map((c) => ContactCard(contact: c, onTap: () => _callContact(c)))
          .toList(),
    );
  }

  Widget _buildAppGrid() {
    if (_apps.isEmpty) {
      return _emptyState('No apps yet.\nTap Home 10 times for settings.');
    }

    return LauncherGrid(
      children: _apps
          .map(
            (a) => AppIconTile(
              label: a.label,
              icon: a.icon,
              onTap: () => _launchApp(a),
            ),
          )
          .toList(),
    );
  }

  Widget _emptyState(String message) {
    return Container(
      padding: const EdgeInsets.all(16),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF111111),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: const TextStyle(color: Colors.white70, fontSize: 18),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildHomeActions() {
    return Container(
      padding: const EdgeInsets.all(12),
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Row(
        children: [
          Expanded(
            child: SosButton(
              sosNumber: _sosNumber,
              onDemoHold: preview == null
                  ? null
                  : () {
                      preview!.chapter('sos');
                      preview!.simulate('No call or text sent');
                    },
            ),
          ),
          const SizedBox(width: 12),
          SizedBox.square(
            dimension: 72,
            child: IconButton.filled(
              tooltip: 'Voice assistant',
              iconSize: 36,
              style: IconButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _showAssistant,
              icon: const Icon(Icons.mic_rounded),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 72,
            height: 72,
            child: ElevatedButton(
              onPressed: _toggleTorch,
              style: ElevatedButton.styleFrom(
                backgroundColor: _torchOn
                    ? Theme.of(context).colorScheme.primary
                    : const Color(0xFF333333),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Icon(
                _torchOn ? Icons.flashlight_on : Icons.flashlight_off,
                size: 36,
                color: _torchOn ? Colors.black : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
