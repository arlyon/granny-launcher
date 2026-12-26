import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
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
      String? text;
      if (action == 'reply') {
        String draft = '';
        text = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text('Reply to ${entry.title} · ${entry.app}'),
            content: TextField(
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              onChanged: (value) => draft = value.trim(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (draft.isNotEmpty) Navigator.pop(context, draft);
                },
                child: const Text('Send'),
              ),
            ],
          ),
        );
        if (text == null || !mounted) return;
      }
      final ok = await widget.service.act(entry, action, text);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Action unavailable. Open the original app to continue.',
            ),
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

  @override
  Widget build(BuildContext context) {
    final first = widget.entries.first;
    final alert = first.kind == EntryKind.alert;
    final name = first.name ?? (first.title.isEmpty ? first.app : first.title);
    return InkWell(
      onTap: alert ? () => _act(first, 'open') : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (alert)
              const Icon(Icons.notifications_none)
            else
              FutureBuilder<Uint8List?>(
                future: _photo,
                builder: (_, snap) => CircleAvatar(
                  radius: 22,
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
                  for (final item in widget.entries) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${item.app} · ${_stamp(item)}',
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFFBDCAD8),
                      ),
                    ),
                    if (item.body.isNotEmpty)
                      Text(
                        item.body,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (!alert)
                      Wrap(
                        spacing: 8,
                        children: [
                          if (item.dialable || item.package != null)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _act(
                                      item,
                                      item.canReply ? 'reply' : 'open',
                                    ),
                              child: Text(switch (item.kind) {
                                EntryKind.call => 'Call back',
                                EntryKind.sms => 'Reply',
                                _ =>
                                  item.canReply
                                      ? 'Reply'
                                      : item.live
                                      ? 'Open'
                                      : 'Open app',
                              }),
                            ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _act(item, 'handled'),
                            child: const Text(
                              'Done',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                        ],
                      ),
                  ],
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
