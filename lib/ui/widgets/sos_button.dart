import 'dart:async';
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/communication_service.dart';

class SosButton extends StatefulWidget {
  final String? sosNumber;

  final VoidCallback? onDemoHold;
  const SosButton({super.key, required this.sosNumber, this.onDemoHold});

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton>
    with SingleTickerProviderStateMixin {
  bool _isCalling = false;
  int? _pointer;
  Timer? _timer;
  static const _duration = Duration(seconds: 2);
  late final _progress = AnimationController(vsync: this, duration: _duration);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _cancel);
  }

  void _cancel() {
    _timer?.cancel();
    _pointer = null;
    _progress.reset();
  }

  void _start(PointerDownEvent event) {
    if (_isCalling || _pointer != null || event.buttons != 1) return;
    _pointer = event.pointer;
    _progress.forward(from: 0);
    _timer = Timer(_duration, () {
      _cancel();
      if (widget.onDemoHold case final onDemoHold?) return onDemoHold();
      HapticFeedback.heavyImpact();
      _onPressed(context);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _call(String number) async {
    try {
      if (await Permission.phone.isGranted) {
        await AndroidIntent(
          action: 'android.intent.action.CALL',
          data: 'tel:$number',
        ).launch();
        return;
      }
    } catch (_) {}
    final uri = Uri.parse('tel:$number');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _sendLocationSms(String number) async {
    String msg = "SOS! I need help.";
    try {
      if (await Geolocator.isLocationServiceEnabled()) {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 10),
            ),
          );
          msg =
              "SOS! I need help. My location: https://www.google.com/maps/search/?api=1&query=${pos.latitude},${pos.longitude}";
        }
      }
    } catch (e) {
      debugPrint("Error getting location: $e");
    }

    try {
      await CommunicationService.sendBackgroundSms(number, msg);
    } catch (e) {
      debugPrint("SMS Error: $e");
    }
  }

  Future<void> _onPressed(BuildContext context) async {
    final number = widget.sosNumber;
    if (number == null || number.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No SOS number configured. Please enter admin mode to set it up.',
            style: TextStyle(fontSize: 18),
          ),
          backgroundColor: Color(0xFF880000),
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }

    setState(() => _isCalling = true);

    // Fire both in parallel: SMS waits for location while call goes out immediately.
    unawaited(_sendLocationSms(number));
    try {
      await _call(number);
    } finally {
      if (mounted) setState(() => _isCalling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: !_isCalling,
      hint: 'Hold for two seconds to call and send an emergency text',
      child: Listener(
        onPointerDown: _start,
        onPointerUp: (e) {
          if (e.pointer == _pointer) _cancel();
        },
        onPointerCancel: (e) {
          if (e.pointer == _pointer) _cancel();
        },
        onPointerMove: (e) {
          if (e.pointer == _pointer &&
              !(Offset.zero & context.size!).contains(e.localPosition)) {
            _cancel();
          }
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 72,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedBuilder(
                  animation: _progress,
                  builder: (_, _) => LinearProgressIndicator(
                    value: _progress.value,
                    color: const Color(0xFFD12C36),
                    backgroundColor: const Color(0xFF991C2B),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _isCalling ? 'Calling…' : 'Hold for SOS',
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
