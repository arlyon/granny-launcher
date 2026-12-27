import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import '../../services/app_service.dart';
import '../../services/notif_service.dart';

class NotifTile extends StatefulWidget {
  final List<InboxEntry> entries;
  final NotifService service;
  const NotifTile({super.key, required this.entries, required this.service});

  @override
  State<NotifTile> createState() => _NotifTileState();
}

class _NotifTileState extends State<NotifTile> {
  bool _busy = false;
  late final _photo = _loadPhoto();
  final _icons = <String, Future<Uint8List?>>{};

  Future<Uint8List?> _loadPhoto() async {
    final id = widget.entries.first.contact;
    if (id == null) return null;
    final contact = await FlutterContacts.get(
      id,
      properties: ContactProperties.all,
    );
    return contact?.photo?.thumbnail;
  }

  Future<void> _act(InboxEntry entry, String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ok = await widget.service.act(entry, action);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(switch (action) {
              'call' => 'Could not place the call. Check phone permission.',
              'open' => 'Could not open ${entry.app}.',
              _ => 'Could not update this item. Please try again.',
            }),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _stamp(InboxEntry item) {
    final date = DateTime.fromMillisecondsSinceEpoch(item.time);
    final local = MaterialLocalizations.of(context);
    final time = local.formatTimeOfDay(TimeOfDay.fromDateTime(date));
    return DateUtils.isSameDay(date, DateTime.now())
        ? time
        : '${local.formatShortDate(date)} · $time';
  }

  Widget _source(InboxEntry item, double size) {
    final package = item.package;
    final fallback = Icon(switch (item.kind) {
      EntryKind.call || EntryKind.missed => Icons.phone_missed,
      EntryKind.alert => Icons.notifications_none,
      _ => Icons.chat_bubble_outline,
    }, size: size);
    if (package == null) return fallback;
    return FutureBuilder<Uint8List?>(
      future: _icons.putIfAbsent(
        package,
        () => AppService().getAppIcon(package),
      ),
      builder: (_, snap) => snap.hasData
          ? Image.memory(
              snap.data!,
              width: size,
              height: size,
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback,
    );
  }

  Widget _entry(InboxEntry item, {required bool alert}) {
    final canOpen = item.canOpen;
    final call = item.kind == EntryKind.call;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: widget.entries.length > 1 && canOpen && !_busy
              ? () => _act(item, 'open')
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (!alert) ...[
                            _source(item, 20),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              '${item.app} · ${_stamp(item)}',
                              style: const TextStyle(
                                fontSize: 15,
                                color: Color(0xFFBDCAD8),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (item.body.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          item.body,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                if (canOpen && !alert && !call)
                  const Icon(Icons.chevron_right, color: Colors.white70),
              ],
            ),
          ),
        ),
        if (!alert)
          Wrap(
            spacing: 8,
            children: [
              if (item.dialable)
                TextButton.icon(
                  onPressed: _busy ? null : () => _act(item, 'call'),
                  icon: const Icon(Icons.call_outlined),
                  label: const Text('Call'),
                ),
              TextButton.icon(
                onPressed: _busy ? null : () => _act(item, 'handled'),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.check, size: 20),
                label: Text(call ? 'Done' : 'Mark as done'),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.entries.first;
    final alert = first.kind == EntryKind.alert;
    final name = first.name ?? (first.title.isEmpty ? first.app : first.title);
    return InkWell(
      onTap: widget.entries.length == 1 && first.canOpen && !_busy
          ? () => _act(first, 'open')
          : null,
      child: Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (alert)
              _source(first, 32)
            else
              FutureBuilder<Uint8List?>(
                future: _photo,
                builder: (_, snap) => CircleAvatar(
                  radius: 24,
                  backgroundColor: const Color(0xFF21374D),
                  backgroundImage: snap.hasData
                      ? MemoryImage(snap.data!)
                      : null,
                  child: snap.hasData
                      ? null
                      : Text(name.characters.firstOrNull?.toUpperCase() ?? '?'),
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final item in widget.entries) _entry(item, alert: alert),
                ],
              ),
            ),
            if (alert && first.canDismiss)
              IconButton(
                tooltip: 'Dismiss',
                onPressed: _busy ? null : () => _act(first, 'dismiss'),
                icon: const Icon(Icons.close),
              ),
          ],
        ),
      ),
    );
  }
}
