import 'dart:async';

import 'package:admin9_app_flutter/app/routing/app_router.gr.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences.dart';
import 'package:admin9_app_flutter/app/startup/startup_provider.dart';
import 'package:admin9_app_flutter/app/startup/startup_state.dart';
import 'package:admin9_app_flutter/features/media/presentation/pages/article_page.dart';
import 'package:admin9_app_flutter/features/media/presentation/pages/image_viewer_page.dart';
import 'package:admin9_app_flutter/features/media/presentation/pages/media_page.dart';
import 'package:admin9_app_flutter/features/media/presentation/pages/video_page.dart';
import 'package:admin9_app_flutter/features/media/presentation/providers/media_scenario_provider.dart';
import 'package:admin9_app_flutter/features/privacy/presentation/pages/privacy_page.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../app/support/test_admin9_app.dart';

void main() {
  testWidgets('article images open the in-process root viewer and return', (
    tester,
  ) async {
    await pumpTestAdmin9App(tester);
    await tester.tap(find.text('媒体'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaPage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('media-open-article')));
    await tester.pumpAndSettle();
    expect(find.byType(ArticlePage), findsOneWidget);

    final second = find.byKey(
      const ValueKey('article-image-assets/images/onboarding/read.jpg'),
    );
    await tester.ensureVisible(second);
    final articleScroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ArticlePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final offsetBeforePreview = articleScroll.position.pixels;
    await tester.tap(second);
    await _pumpUntil(tester, find.byType(ImageViewerPage));
    expect(find.byType(ImageViewerPage), findsOneWidget);
    expect(find.byType(ArticlePage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(ImageViewerPage), findsOneWidget);
    expect(find.byType(ArticlePage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('2/3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('a-image-viewer-close')));
    await _pumpUntilGone(tester, find.byType(ImageViewerPage));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(ImageViewerPage), findsNothing);
    expect(find.byType(ArticlePage), findsOneWidget);
    expect(articleScroll.position.pixels, closeTo(offsetBeforePreview, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('limited mode rejects a direct third-party video route', (
    tester,
  ) async {
    await pumpTestAdmin9App(
      tester,
      startupRepository: FakeCompletedStartupRepository(
        preferences: const StartupPreferences(),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('privacy-limited')));
    await tester.pumpAndSettle();
    final navigation = find.byType(FBottomNavigationBar);
    await tester.tap(
      find.descendant(of: navigation, matching: find.text('媒体')),
    );
    await tester.pumpAndSettle();

    unawaited(
      tester
          .element(find.byType(MediaPage))
          .pushRoute(VideoRoute(scenarioId: 'network-mp4')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(VideoPage), findsOneWidget);
    expect(find.text('需要开启完整功能'), findsOneWidget);
    expect(find.text('网络 MP4'), findsNothing);

    await tester.tap(find.text('开启完整功能'));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyPage), findsOneWidget);
  });

  testWidgets(
    'withdrawal disposes the online player while fullscreen is open',
    (tester) async {
      final previousPlatform = VideoPlayerPlatform.instance;
      final platform = _VideoPlatform();
      VideoPlayerPlatform.instance = platform;
      addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);
      await pumpTestAdmin9App(tester, size: const Size(460, 844));
      final navigation = find.byType(FBottomNavigationBar);
      await tester.tap(
        find.descendant(of: navigation, matching: find.text('媒体')),
      );
      await tester.pumpAndSettle();
      unawaited(
        tester
            .element(find.byType(MediaPage))
            .pushRoute(VideoRoute(scenarioId: 'network-mp4')),
      );
      await tester.pumpAndSettle();
      expect(find.text('网络 MP4'), findsNWidgets(2));

      final container = ProviderScope.containerOf(
        tester.element(find.byType(VideoPage)),
      );
      await tester.tap(find.byKey(const ValueKey('video-fullscreen')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video-fullscreen-close')),
        findsOneWidget,
      );
      expect(platform.disposals, 0);

      expect(
        await container
            .read(startupCoordinatorProvider.notifier)
            .withdrawPrivacy(),
        isTrue,
      );
      expect(
        container.read(startupCoordinatorProvider).accessMode,
        AccessMode.limited,
      );
      expect(
        container.read(mediaScenarioCatalogProvider).videoById('network-mp4'),
        isNull,
      );
      await tester.pumpAndSettle();

      // Let the plugin finish cancelling the platform event subscription.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(platform.disposals, 1);
      expect(find.bySemanticsLabel('播放视频'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-close')));
      await tester.pumpAndSettle();
      expect(find.text('需要开启完整功能'), findsOneWidget);
      expect(find.text('网络 MP4'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 40 && finder.evaluate().isEmpty; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _pumpUntilGone(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 40 && finder.evaluate().isNotEmpty; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

final class _VideoPlatform extends VideoPlayerPlatform {
  int disposals = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final events = StreamController<VideoEvent>();
    events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(320, 180),
        duration: const Duration(seconds: 10),
      ),
    );
    return events.stream;
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();

  @override
  Future<void> dispose(int playerId) async {
    disposals++;
  }
}
