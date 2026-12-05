import 'package:flutter/material.dart';

class FallbackHeader extends StatelessWidget {
  final String? playlistName;
  const FallbackHeader({super.key, this.playlistName});

  @override
  Widget build(BuildContext context) {
    final shade = 700 - ((playlistName?.hashCode ?? 0) % 5) * 100;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.grey[shade]!, Colors.grey[shade + 200]!],
        ),
      ),
      child: const Center(child: Icon(Icons.queue_music, size: 80, color: Colors.white)),
    );
  }
}
