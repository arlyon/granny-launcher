import 'dart:typed_data';
import 'package:flutter/material.dart';

class AppIconTile extends StatelessWidget {
  final String label;
  final Uint8List? icon;
  final VoidCallback onTap;

  const AppIconTile({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(
            dimension: 60,
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(18),
              child: ColoredBox(
                color: const Color(0xFF21374D),
                child: icon != null
                    ? Image.memory(icon!, fit: BoxFit.cover)
                    : const Icon(Icons.apps, color: Colors.white70, size: 48),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
