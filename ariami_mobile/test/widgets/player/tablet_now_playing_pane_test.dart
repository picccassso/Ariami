import 'dart:io';

import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_mobile/services/playback_manager.dart';
import 'package:ariami_mobile/utils/constants.dart';
import 'package:ariami_mobile/utils/responsive.dart';
import 'package:ariami_mobile/widgets/player/tablet_now_playing_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_support/sqflite_mock.dart';

void main() {
  installSqfliteTestMocks();

  setUpAll(() async {
    final docsDir = await Directory.systemTemp.createTemp('ariami_pane_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => docsDir.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (call) async => call.method == 'check' ? <String>['none'] : null,
    );
  });

  group('Tablet split-pane responsive metrics', () {
    testWidgets('enables split-pane on Fire HD 8 landscape and larger tablets',
        (tester) async {
      Future<void> pumpAtSize(
          Size size, void Function(BuildContext) verify) async {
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
              isOpen: true,
              onOpenFullPlayer: () {},
              onCollapse: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('tablet-pane-collapse')), findsNothing);
    });
  });

  group('TabletNowPlayingPane transport and dismiss gesture', () {
    PlaybackManager managerWithSong() {
      final manager = PlaybackManager();
      // The queue state is adopted synchronously; starting the stream needs a
      // server these tests don't have, and that future never completes inside
      // a widget test's fake-async zone, so it is ignored.
      manager
          .applyConnectSnapshot(
            AriamiPlaybackSnapshot(
              queue: const [
                {'id': 's1', 'title': 'Song One', 'artist': 'Artist'},
              ],
              currentIndex: 0,
              positionMs: 0,
              durationMs: 60000,
              isPlaying: true,
              shuffle: false,
              repeatMode: 'off',
              volume: 1,
            ),
          )
          .ignore();
      return manager;
    }

    Widget pumpPane(PlaybackManager manager,
        {required VoidCallback onCollapse}) {
      return MaterialApp(
        theme: ThemeData.dark().copyWith(
          extensions: const [PlayerColors.dark],
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: TabletNowPlayingPane(
              playbackManager: manager,
              width: 276,
              isOpen: true,
              onOpenFullPlayer: () {},
              onCollapse: onCollapse,
            ),
          ),
        ),
      );
    }

    testWidgets('shows shuffle and repeat controls', (tester) async {
      final manager = managerWithSong();

      await tester.pumpWidget(pumpPane(manager, onCollapse: () {}));
      await tester.pump();
      expect(manager.currentSong, isNotNull);

      expect(find.byKey(const ValueKey('tablet-pane-shuffle')), findsOneWidget);
      expect(find.byKey(const ValueKey('tablet-pane-repeat')), findsOneWidget);
    });

    testWidgets('swiping right past the threshold collapses the pane',
        (tester) async {
      final manager = managerWithSong();
      var collapsed = false;

      await tester.pumpWidget(
        pumpPane(manager, onCollapse: () => collapsed = true),
      );
      await tester.pump();

      final handle = tester.getCenter(
        find.byKey(const ValueKey('tablet-pane-play-pause')),
      );
      await tester.dragFrom(handle, const Offset(160, 0));
      await tester.pump();

      expect(collapsed, isTrue);
    });

    testWidgets('a short right swipe snaps back without collapsing',
        (tester) async {
      final manager = managerWithSong();
      var collapsed = false;

      await tester.pumpWidget(
        pumpPane(manager, onCollapse: () => collapsed = true),
      );
      await tester.pump();

      final handle = tester.getCenter(
        find.byKey(const ValueKey('tablet-pane-play-pause')),
      );
      await tester.dragFrom(handle, const Offset(30, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(collapsed, isFalse);
    });
  });
}
