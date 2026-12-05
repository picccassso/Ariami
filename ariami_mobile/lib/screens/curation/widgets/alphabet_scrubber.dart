import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../utils/constants.dart';

const List<String> kAlphabetIndexLetters = [
  '#', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
];

String curationIndexLetter(String rawName) {
  final trimmed = rawName.trim();
  if (trimmed.isEmpty) return '#';
  final first = trimmed[0].toUpperCase();
  final code = first.codeUnitAt(0);
  return (code >= 65 && code <= 90) ? first : '#';
}

class AlphabetScrubberList<T> extends StatefulWidget {
  const AlphabetScrubberList({
    super.key,
    required this.items,
    required this.labelOf,
    required this.itemBuilder,
    this.itemExtent = 64.0,
    this.headerExtent = 28.0,
    this.showScrubber = true,
    this.showSectionHeaders = true,
  });

  final List<T> items;
  final String Function(T item) labelOf;
  final Widget Function(BuildContext context, T item, int index) itemBuilder;
  final double itemExtent, headerExtent;
  final bool showScrubber, showSectionHeaders;

  @override
  State<AlphabetScrubberList<T>> createState() => _AlphabetScrubberListState<T>();
}

class _AlphabetScrubberListState<T> extends State<AlphabetScrubberList<T>> {
  final _scrollController = ScrollController();
  late List<({String? header, T? item, int index})> _rows;
  late Map<String, double> _letterOffsets;
  late Set<String> _availableLetters;
  String? _activeLetter;
  double? _activeY;

  @override
  void initState() {
    super.initState();
    _rebuildIndex();
  }

  @override
  void didUpdateWidget(covariant AlphabetScrubberList<T> old) {
    super.didUpdateWidget(old);
    if (!identical(old.items, widget.items) ||
        old.showSectionHeaders != widget.showSectionHeaders ||
        old.itemExtent != widget.itemExtent ||
        old.headerExtent != widget.headerExtent) {
      _rebuildIndex();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _rebuildIndex() {
    final rows = <({String? header, T? item, int index})>[];
    final offsets = <String, double>{};
    final available = <String>{};
    var y = 0.0;
    String? current;
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      final letter = curationIndexLetter(widget.labelOf(item));
      available.add(letter);
      offsets.putIfAbsent(letter, () => y);
      if (widget.showSectionHeaders && letter != current) {
        current = letter;
        rows.add((header: letter, item: null, index: -1));
        y += widget.headerExtent;
      }
      rows.add((header: null, item: item, index: i));
      y += widget.itemExtent;
    }
    _rows = rows;
    _letterOffsets = offsets;
    _availableLetters = available;
  }

  String _nearestLetter(String target) {
    if (_letterOffsets.containsKey(target)) return target;
    final start = kAlphabetIndexLetters.indexOf(target);
    if (start != -1) {
      for (final step in const [1, -1]) {
        for (var i = start + step; i >= 0 && i < kAlphabetIndexLetters.length; i += step) {
          if (_letterOffsets.containsKey(kAlphabetIndexLetters[i])) return kAlphabetIndexLetters[i];
        }
      }
    }
    return _letterOffsets.keys.first;
  }

  void _jumpTo(double localY, double railHeight) {
    if (_letterOffsets.isEmpty || railHeight <= 0) return;
    final idx = ((localY / railHeight).clamp(0.0, 0.9999) * kAlphabetIndexLetters.length)
        .floor()
        .clamp(0, kAlphabetIndexLetters.length - 1);
    final letter = _nearestLetter(kAlphabetIndexLetters[idx]);
    final offset = _letterOffsets[letter];
    if (offset == null) return;
    if (_activeLetter != letter) HapticFeedback.selectionClick();
    setState(() {
      _activeLetter = letter;
      _activeY = localY.clamp(0.0, railHeight);
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(offset.clamp(0.0, _scrollController.position.maxScrollExtent));
    }
  }

  void _endScrub() {
    if (_activeLetter != null || _activeY != null) {
      setState(() => _activeLetter = _activeY = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final showRail = widget.showScrubber && _availableLetters.length > 1;
    return Stack(
      children: [
        ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.only(right: showRail ? 26.0 : 0.0),
          itemCount: _rows.length,
          itemExtentBuilder: (i, _) =>
              i >= 0 && i < _rows.length && _rows[i].header != null ? widget.headerExtent : widget.itemExtent,
          itemBuilder: (context, i) {
            final row = _rows[i];
            if (row.header == null) return widget.itemBuilder(context, row.item as T, row.index);
            return Container(
              height: widget.headerExtent,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.border))),
              child: Text(row.header!, style: AppTheme.heading(13, color: colors.textSecondary)),
            );
          },
        ),
        if (showRail) _buildRail(colors),
        if (showRail && _activeLetter != null && _activeY != null)
          Positioned(
            right: 36,
            top: (_activeY! - 22).clamp(8.0, 600.0),
            child: IgnorePointer(
              child: Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.popover,
                  borderRadius: BorderRadius.circular(AppTheme.panelRadius),
                  border: Border.all(color: colors.border),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 3))],
                ),
                child: Text(_activeLetter!, style: AppTheme.heading(22, color: colors.textPrimary)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRail(PlayerColors colors) => Positioned(
        top: 4,
        bottom: 4,
        right: 2,
        width: 24,
        child: LayoutBuilder(
          builder: (_, constraints) {
            void jump(Offset pos) => _jumpTo(pos.dy, constraints.maxHeight);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => jump(d.localPosition),
              onTapUp: (_) => _endScrub(),
              onTapCancel: _endScrub,
              onVerticalDragStart: (d) => jump(d.localPosition),
              onVerticalDragUpdate: (d) => jump(d.localPosition),
              onVerticalDragEnd: (_) => _endScrub(),
              onVerticalDragCancel: _endScrub,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final letter in kAlphabetIndexLetters)
                    Expanded(
                      child: Center(
                        child: Text(
                          letter,
                          style: TextStyle(
                            fontSize: 9.5,
                            height: 1.0,
                            fontWeight: _activeLetter == letter ? FontWeight.w700 : FontWeight.w600,
                            color: _activeLetter == letter
                                ? colors.textPrimary
                                : _availableLetters.contains(letter)
                                    ? colors.textSecondary
                                    : colors.textSecondary.withValues(alpha: 0.28),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      );
}
