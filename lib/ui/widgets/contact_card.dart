import 'package:flutter/material.dart';
import '../../models/app_contact.dart';

class ContactCard extends StatelessWidget {
  final AppContact contact;
  final VoidCallback onTap;

  const ContactCard({super.key, required this.contact, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildAvatar(),
            const SizedBox(height: 8),
            Text(
              contact.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar() {
    if (contact.photo != null) {
      return CircleAvatar(
        radius: 34,
        backgroundImage: MemoryImage(contact.photo!),
      );
    }
    return CircleAvatar(
      radius: 34,
      backgroundColor: const Color(0xFF21374D),
      child: Text(
        contact.name.isNotEmpty
            ? contact.name.characters.first.toUpperCase()
            : '?',
        style: const TextStyle(
          color: Color(0xFFBADBFF),
          fontSize: 28,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
