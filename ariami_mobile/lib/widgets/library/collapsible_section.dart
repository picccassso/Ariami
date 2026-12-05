import 'package:flutter/material.dart';

import '../../utils/shared_preferences_cache.dart';

class CollapsibleSection extends StatefulWidget {
  const CollapsibleSection({
    super.key,
    required this.title,
    required this.child,
    this.initiallyExpanded = true,
    this.persistenceKey,
  });

  final String title;
  final Widget child;
  final bool initiallyExpanded;
  final String? persistenceKey;

  @override
  State<CollapsibleSection> createState() => _CollapsibleSectionState();
}

class _CollapsibleSectionState extends State<CollapsibleSection> {
  static const _duration = Duration(milliseconds: 250);
  late bool _isExpanded;

  @override
  void initState() {
    super.initState();
    final key = widget.persistenceKey;
    _isExpanded = key != null
        ? (sharedPrefs.getBool(key) ?? widget.initiallyExpanded)
        : widget.initiallyExpanded;
  }

  void _toggle() {
    setState(() => _isExpanded = !_isExpanded);
    if (widget.persistenceKey case final key?) sharedPrefs.setBool(key, _isExpanded);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  AnimatedRotation(
                    turns: _isExpanded ? 0.5 : 0.0,
                    duration: _duration,
                    curve: Curves.easeInOut,
                    child: const Icon(Icons.expand_more),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: _duration,
            curve: Curves.easeInOut,
            child: _isExpanded ? widget.child : const SizedBox.shrink(),
          ),
        ],
      );
}
