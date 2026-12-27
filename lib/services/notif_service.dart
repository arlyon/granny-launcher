import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'preview_device.dart';

enum EntryKind { call, sms, missed, chat, alert }

class InboxEntry {
  InboxEntry(Map<Object?, Object?> row)
    : kind = EntryKind.values.byName(row['kind'] as String),
      thread = row['thread'] as String,
      key = row['key'] as String?,
      time = row['time'] as int,
      app =
          row['app'] as String? ??
          (row['kind'] == 'call' ? 'Phone' : 'Text message'),
      package = row['package'] as String?,
      title = row['title'] as String,
      name = row['name'] as String?,
      contact = row['contact'] as String?,
      number = row['number'] as String? ?? '',
      body = row['body'] as String,
      live = row['live'] == true,
      canDismiss = row['dismiss'] == true;

  final EntryKind kind;
  final String thread, app, title, body, number;
  final String? name, contact, key, package;
  final int time;
  final bool live, canDismiss;

  bool get canOpen =>
      kind != EntryKind.call &&
      (kind == EntryKind.alert ||
          kind == EntryKind.sms ||
          live ||
          package != null);

  bool get dialable => RegExp(r'^\+?[0-9]{3,15}$').hasMatch(number);
  String get person {
    if (contact != null) return 'contact:$contact';
    if (dialable) return 'number:$number';
    return 'thread:$thread';
  }

  Map<String, Object?> get target => {
    'key': key,
    'thread': thread,
    'time': time,
  };
}

class Inbox {
  final messages = <String, List<InboxEntry>>{};
  final alerts = <InboxEntry>[];
  final bool connected, calls, sms;

  Inbox(Map<Object?, Object?> data)
    : connected = data['connected'] == true,
      calls = data['calls'] == true,
      sms = data['sms'] == true {
    final rows = (data['rows'] as List).cast<Map<Object?, Object?>>();
    final entries = <InboxEntry>[];
    for (final row in rows) {
      if ((row['handled'] as int? ?? 0) >= (row['time'] as int)) continue;
      entries.add(InboxEntry(row));
    }
    entries.sort((a, b) => b.time.compareTo(a.time));
    for (final entry in entries) {
      if (entry.kind == EntryKind.alert) {
        alerts.add(entry);
      } else {
        messages.putIfAbsent(entry.person, () => []).add(entry);
      }
    }
  }
}

class NotifService extends ChangeNotifier {
  static const _channel = MethodChannel('granny_launcher/notif_control');
  static const _system = MethodChannel('granny_launcher/system');
  Inbox? inbox;
  bool failed = false;
  bool _disposed = false;
  bool _visible = true;
  Timer? _debounce;
  int _generation = 0;
  late final AppLifecycleListener _lifecycle;

  final Future<void> Function()? openSmsInbox;

  NotifService({this.openSmsInbox}) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed' && _visible) {
        _debounce ??= Timer(const Duration(milliseconds: 350), () {
          _debounce = null;
          refresh();
        });
      }
    });
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _visible = true;
        refresh();
      },
      onPause: () => _visible = false,
    );
    refresh();
  }

  Future<void> refresh([InboxEntry? handled]) async {
    if (_disposed || (!_visible && handled == null)) return;
    if (preview case final device?) {
      if (handled != null) {
        device.rows.removeWhere((row) => row['thread'] == handled.thread);
      }
      inbox = Inbox({
        'connected': true,
        'calls': true,
        'sms': true,
        'rows': device.rows,
      });
      notifyListeners();
      return;
    }
    final generation = ++_generation;
    try {
      final data = await _channel.invokeMapMethod<Object?, Object?>(
        handled == null ? 'snapshot' : 'handled',
        handled?.target,
      );
      if (_disposed || generation != _generation) return;
      inbox = Inbox(data!);
      failed = false;
    } on PlatformException {
      if (_disposed || generation != _generation) return;
      failed = true;
    }
    notifyListeners();
  }

  Future<bool> _open(InboxEntry entry) async {
    if (!entry.canOpen) return false;
    try {
      if (entry.kind == EntryKind.sms) {
        if (entry.dialable &&
            await launchUrl(
              Uri(scheme: 'sms', path: entry.number),
              mode: LaunchMode.externalApplication,
            )) {
          return true;
        }
      } else if (entry.live || entry.kind == EntryKind.alert) {
        if (await _channel.invokeMethod<bool>('open', entry.target) == true) {
          return true;
        }
      }
    } on PlatformException {
      // An app can withdraw its notification after the inbox was rendered.
    }
    if (entry.kind == EntryKind.sms && openSmsInbox != null) {
      await openSmsInbox!();
      return true;
    }
    if (entry.package == null || entry.kind == EntryKind.alert) return false;
    return await _system.invokeMethod<bool>('launchApp', {
          'package': entry.package,
        }) ??
        false;
  }

  Future<bool> act(InboxEntry entry, String operation) async {
    try {
      if (operation == 'call') {
        if (!entry.dialable || entry.kind == EntryKind.alert) return false;
        if (preview case final device?) {
          device.simulate('Calling ${entry.name ?? entry.title}');
          return true;
        }
        return await _channel.invokeMethod<bool>('call', {
              'number': entry.number,
            }) ??
            false;
      }
      if (preview case final device?) {
        if (operation == 'open') {
          device.simulate('Opening ${entry.app}');
        } else {
          await refresh(entry);
        }
        return true;
      }
      if (operation == 'handled') {
        await refresh(entry);
        return !failed;
      }
      if (operation == 'open') return await _open(entry);
      if (operation != 'dismiss') return false;
      final ok =
          await _channel.invokeMethod<bool>('dismiss', entry.target) ?? false;
      await refresh();
      return ok;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> settings() => _channel.invokeMethod<void>('settings');

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _lifecycle.dispose();
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
