import 'package:flutter/material.dart';

import '../../utils/constants.dart';
import '../../utils/responsive.dart';

class SleeveHeader extends StatelessWidget {
  const SleeveHeader({super.key, required this.cover});

  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ScreenGround(),
        FlexibleSpaceBar(
          background: Padding(
            padding: EdgeInsets.fromLTRB(20, top, 20, 8),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isExpandedWidth(context) ? 280 : 200,
                ),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.coverRadius),
                    child: cover,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class ScreenGround extends StatelessWidget {
  const ScreenGround({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final screen = MediaQuery.sizeOf(context);
    return LayoutBuilder(
      builder: (_, box) {
        if (box.maxWidth <= 0 || box.maxHeight <= 0) {
          return const SizedBox.shrink();
        }
        final left = screen.width - box.maxWidth;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-left / box.maxWidth * 2 - 1, -1),
              end: Alignment(1, screen.height / box.maxHeight * 2 - 1),
              colors: [colors.base, colors.baseB],
            ),
          ),
        );
      },
    );
  }
}

class SleeveTitle extends StatelessWidget {
  const SleeveTitle({
    super.key,
    required this.title,
    this.subtitle,
    required this.meta,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 12),
  });

  final String title;
  final Widget? subtitle;
  final String meta;
  final EdgeInsets padding;

  static TextStyle subtitleStyle(BuildContext context) => TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: context.colors.textPrimary,
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(44, color: colors.textPrimary),
          ),
          const SizedBox(height: 12),
          if (subtitle != null) ...[subtitle!, const SizedBox(height: 2)],
          Text(
            meta,
            style: TextStyle(
              fontSize: 14,
              color: colors.textSecondary,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
