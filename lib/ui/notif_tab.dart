import 'package:flutter/material.dart';
import '../services/notif_service.dart';
import 'widgets/notif_tile.dart';

class NotifTab extends StatelessWidget {
  final NotifService service;
  final VoidCallback? onPhone;
  const NotifTab({super.key, required this.service, this.onPhone});

  String _section(InboxEntry item, DateTime today) {
    final date = DateTime.fromMillisecondsSinceEpoch(item.time);
    if (DateUtils.isSameDay(date, today)) return 'Today';
    if (DateUtils.isSameDay(date, DateUtils.addDaysToDate(today, -1))) {
      return 'Yesterday';
    }
    return 'Earlier';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) {
      final messages = onPhone != null;
      final data = service.inbox;
      final groups = messages
          ? data?.messages.values.toList()
          : data?.alerts.map((a) => [a]).toList();
      final today = DateTime.now();
      final sections = <String, List<List<InboxEntry>>>{};
      for (final group in groups ?? <List<InboxEntry>>[]) {
        sections.putIfAbsent(_section(group.first, today), () => []).add(group);
      }
      final partial = messages && data != null && (!data.calls || !data.sms);
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        messages ? 'Messages' : 'Updates',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                if (messages)
                  FilledButton.icon(
                    onPressed: onPhone,
                    icon: const Icon(Icons.phone),
                    label: const Text('Phone'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: service.refresh,
              child: ListView(
                key: PageStorageKey(messages),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  if (service.failed)
                    TextButton(
                      onPressed: service.refresh,
                      child: const Text('Could not refresh. Try again'),
                    )
                  else if (data == null)
                    const Center(child: CircularProgressIndicator()),
                  if (data != null && !data.connected)
                    const Text(
                      'To see app alerts, enable notification access in Admin Settings › Setup and permissions.',
                    ),
                  if (partial)
                    const Text(
                      'Some calls or texts are unavailable. Check phone and SMS permissions.',
                    ),
                  if (groups != null &&
                      groups.isEmpty &&
                      data!.connected &&
                      !partial &&
                      !service.failed)
                    Padding(
                      padding: const EdgeInsets.only(top: 60),
                      child: Text(
                        messages ? 'You’re all caught up' : 'No updates',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final section in sections.entries) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 16, bottom: 8),
                      child: Text(
                        section.key,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    for (final group in section.value) ...[
                      const Divider(height: 1, color: Colors.white12),
                      NotifTile(
                        key: ValueKey(
                          messages ? group.first.person : group.first.key,
                        ),
                        entries: group,
                        service: service,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
