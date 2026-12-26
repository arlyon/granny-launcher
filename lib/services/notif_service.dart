import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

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
      canReply = row['reply'] == true,
      canDismiss = row['dismiss'] == true;

  final EntryKind kind;
  final String thread, app, title, body, number;
  final String? name, contact, key, package;
  final int time;
  final bool live, canReply, canDismiss;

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

  NotifService() {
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

  Future<bool> act(InboxEntry entry, String operation, [String? text]) async {
    try {
      if (operation == 'handled') {
        await refresh(entry);
        return !failed;
      }
      if (operation == 'open') {
        if (entry.kind == EntryKind.call || entry.kind == EntryKind.sms) {
          if (!entry.dialable) return false;
          return await launchUrl(
            Uri(
              scheme: entry.kind == EntryKind.call ? 'tel' : 'sms',
              path: entry.number,
            ),
            mode: LaunchMode.externalApplication,
          );
        }
        if (entry.kind != EntryKind.alert && !entry.live) {
          return await _system.invokeMethod<bool>('launchApp', {
                'package': entry.package,
              }) ??
              false;
        }
      }
      final ok =
          await _channel.invokeMethod<bool>(operation, {
            ...entry.target,
            'text': text,
          }) ??
          false;
      if (ok && operation == 'reply') await refresh(entry);
      if (!ok || operation == 'dismiss') await refresh();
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
