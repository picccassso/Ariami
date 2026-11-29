import 'package:ariami_mobile/services/playback_manager.dart';
import 'package:ariami_mobile/utils/constants.dart';
import 'package:ariami_mobile/utils/responsive.dart';
import 'package:ariami_mobile/widgets/player/tablet_now_playing_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_support/sqflite_mock.dart';

void main() {
  installSqfliteTestMocks();

  group('Tablet split-pane responsive metrics', () {
    testWidgets('enables split-pane on Fire HD 8 landscape and larger tablets',
        (tester) async {
      Future<void> pumpAtSize(Size size, void Function(BuildContext) verify) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        late BuildContext captured;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                captured = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        verify(captured);
      }

      // Phone portrait: no rail, no split-pane
      await pumpAtSize(const Size(390, 844), (ctx) {
        expect(isExpandedWidth(ctx), isFalse);
        expect(canShowSplitPane(ctx), isFalse);
      });

      // Narrow 8" portrait tablet: rail enabled, split-pane hidden
      await pumpAtSize(const Size(600, 960), (ctx) {
        expect(isExpandedWidth(ctx), isTrue);
        expect(canShowSplitPane(ctx), isFalse);
      });

      // Fire HD 8 landscape: slim rail + compact 276dp split-pane
      await pumpAtSize(const Size(853, 533), (ctx) {
        expect(isExpandedWidth(ctx), isTrue);
        expect(canShowSplitPane(ctx), isTrue);
        expect(tabletInspectorWidth(ctx), 276.0);
      });

      // 11-12" large tablet: slim rail + wider 336dp split-pane
      await pumpAtSize(const Size(1280, 800), (ctx) {
        expect(isExpandedWidth(ctx), isTrue);
        expect(canShowSplitPane(ctx), isTrue);
        expect(tabletInspectorWidth(ctx), 336.0);
      });
    });
  });

  group('TabletNowPlayingPane', () {
    testWidgets('hides itself when no song is playing', (tester) async {
      final playbackManager = PlaybackManager();

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [PlayerColors.dark],
          ),
          home: Scaffold(
            body: TabletNowPlayingPane(
              playbackManager: playbackManager,
              width: 276,
              onOpenFullPlayer: () {},
              onCollapse: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('tablet-pane-collapse')), findsNothing);
    });
  });
}
