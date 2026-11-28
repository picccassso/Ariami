import 'package:flutter/material.dart';

import '../../utils/constants.dart';

class SetupDarkTheme extends StatelessWidget {
  const SetupDarkTheme({super.key, this.child, this.builder})
      : assert(child != null || builder != null,
            'Either child or builder must be provided');

  final Widget? child;
  final WidgetBuilder? builder;

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.setup();
    return Theme(
      data: theme,
      child: ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: Builder(
          builder: (themedContext) =>
              builder != null ? builder!(themedContext) : child!,
        ),
      ),
    );
  }
}
