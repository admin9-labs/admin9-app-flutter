import 'dart:async';

import 'package:admin9_app_flutter/app/routing/app_router.gr.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences.dart';
import 'package:admin9_app_flutter/app/startup/startup_provider.dart';
import 'package:admin9_app_flutter/app/startup/startup_state.dart';
import 'package:admin9_app_flutter/features/home/presentation/pages/home_page.dart';
import 'package:admin9_app_flutter/features/media/data/models/media_scenario.dart';
import 'package:admin9_app_flutter/features/media/data/services/media_audio_controller.dart';
import 'package:admin9_app_flutter/features/media/presentation/pages/audio_page.dart';
import 'package:admin9_app_flutter/features/media/presentation/pages/media_page.dart';
import 'package:admin9_app_flutter/features/media/presentation/providers/media_audio_provider.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:audio_service_platform_interface/method_channel_audio_service.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import '../../app/support/test_admin9_app.dart';

void main() {
  testWidgets(
    'failed service registration stays failed across audio page visits',
    (tester) async {
      // Linux defaults to a no-op implementation. Exercise mobile registration.
      final previousPlatform = AudioServicePlatform.instance;
      AudioServicePlatform.instance = MethodChannelAudioService();
      addTearDown(() => AudioServicePlatform.instance = previousPlatform);
      const channel = MethodChannel(
        'com.ryanheise.audio_service.client.methods',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      var configurationCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'configure');
        configurationCalls++;
        throw PlatformException(code: 'unavailable');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await expectLater(mediaAudioService, throwsA(isA<PlatformException>()));
      await pumpTestAdmin9App(tester);
      expect(find.byType(HomePage), findsOneWidget);
      await _openAudio(tester);
      expect(find.byType(AudioPage), findsOneWidget);
      expect(find.text('音频服务启动失败，请完全退出并重新打开应用。'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('media-open-audio')));
      await tester.pumpAndSettle();
      expect(find.text('音频服务启动失败，请完全退出并重新打开应用。'), findsOneWidget);
      expect(configurationCalls, 1);
    },
  );

  testWidgets('failed media load retries once and suppresses duplicate taps', (
    tester,
  ) async {
    final pending = Completer<void>();
    final controller = _FakeMediaAudioController(
      failuresRemaining: 1,
      pendingSuccessfulLoad: pending,
    );
    addTearDown(controller.dispose);
    await pumpTestAdmin9App(
      tester,
      mediaAudioControllerLoader: () async => controller,
    );

    await _openAudio(tester);
    expect(find.text('音频加载失败，请检查媒体源后重试。'), findsOneWidget);
    expect(controller.loadCalls, 1);

    final retry = find.text('重试');
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(controller.loadCalls, 2);
    expect(find.text('正在加载'), findsOneWidget);

    pending.complete();
    await tester.pumpAndSettle();
    expect(controller.loadCalls, 2);
    expect(controller.forces, [false, true]);
    expect(find.text('Admin9 本地音频'), findsWidgets);
  });

  testWidgets('limited mode passes only bundled audio to the controller', (
    tester,
  ) async {
    final controller = _FakeMediaAudioController();
    addTearDown(controller.dispose);
    await pumpTestAdmin9App(
      tester,
      startupRepository: FakeCompletedStartupRepository(
        preferences: const StartupPreferences(),
      ),
      mediaAudioControllerLoader: () async => controller,
    );

    await tester.tap(find.byKey(const ValueKey('privacy-limited')));
    await tester.pumpAndSettle();
    await _openAudio(tester);

    expect(controller.loadedScenarios.map((scenario) => scenario.id), [
      'local-audio',
    ]);
    expect(
      controller.loadedScenarios.every(
        (scenario) => scenario.access == MediaScenarioAccess.limited,
      ),
      isTrue,
    );
    expect(find.text('Radio Paradise 直播'), findsNothing);
  });

  testWidgets(
    'withdrawing consent reloads background audio after leaving AudioPage',
    (tester) async {
      final controller = _FakeMediaAudioController();
      addTearDown(controller.dispose);
      await pumpTestAdmin9App(
        tester,
        mediaAudioControllerLoader: () async => controller,
      );

      await _openAudio(tester);
      expect(controller.loadedScenarios, hasLength(2));
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(AudioPage), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MediaPage)),
      );

      expect(
        await container
            .read(startupCoordinatorProvider.notifier)
            .withdrawPrivacy(),
        isTrue,
      );
      await tester.pumpAndSettle();

      expect(controller.loadCalls, 2);
      expect(controller.stopCalls, 1);
      expect(controller.loadedScenarios.map((scenario) => scenario.id), [
        'local-audio',
      ]);
      expect(find.text('Radio Paradise 直播'), findsNothing);
    },
  );
  for (final consentStillValid in [true, false]) {
    testWidgets(
      'warm deep link during live playback, consent valid: $consentStillValid',
      (tester) async {
        final repository = FakeCompletedStartupRepository();
        final controller = _FakeMediaAudioController();
        addTearDown(controller.dispose);
        await pumpTestAdmin9App(
          tester,
          startupRepository: repository,
          mediaAudioControllerLoader: () async => controller,
        );
        await _openAudio(tester);
        await tester.tap(find.byKey(const ValueKey('audio-queue-1')));
        await tester.pumpAndSettle();
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        if (!consentStillValid) repository.value = const StartupPreferences();
        final router = AutoRouter.of(tester.element(find.byType(MediaPage)))
            .root;
        await router.replaceAll([
          StartupGateRoute(
            launchReason: LaunchReason.deepLink,
            initialPath: '/app/settings',
          ),
        ]);
        await tester.pumpAndSettle();
        if (consentStillValid) {
          expect(controller.stopCalls, 0);
          expect(controller.loadCalls, 1);
          expect(controller.mediaItemValue?.id, 'live-audio');
          expect(controller.playbackStateValue.playing, isTrue);
        } else {
          expect(controller.stopCalls, 1);
          expect(controller.queueValue.map((item) => item.id), ['local-audio']);
          expect(controller.playbackStateValue.playing, isFalse);
        }
      },
    );
  }

  testWidgets('limited direct live route never initializes the audio service', (
    tester,
  ) async {
    var calls = 0;
    await pumpTestAdmin9App(
      tester,
      startupRepository: FakeCompletedStartupRepository(
        preferences: const StartupPreferences(),
      ),
      mediaAudioControllerLoader: () async {
        calls++;
        throw StateError('unexpected initialization');
      },
    );
    await tester.tap(find.byKey(const ValueKey('privacy-limited')));
    await tester.pumpAndSettle();
    unawaited(
      tester
          .element(find.byType(HomePage))
          .pushRoute(AudioRoute(scenarioId: 'live-audio')),
    );
    await tester.pumpAndSettle();
    expect(find.text('需要开启完整功能'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets(
    'withdrawal during service initialization restricts the eventual controller',
    (tester) async {
      final ready = Completer<MediaAudioController>();
      final controller = _FakeMediaAudioController();
      addTearDown(controller.dispose);
      await pumpTestAdmin9App(
        tester,
        mediaAudioControllerLoader: () => ready.future,
      );
      unawaited(
        tester
            .element(find.byType(HomePage))
            .pushRoute(AudioRoute(scenarioId: 'live-audio')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final coordinator = ProviderScope.containerOf(
        tester.element(find.byType(AudioPage)),
      ).read(startupCoordinatorProvider.notifier);
      expect(await coordinator.withdrawPrivacy(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('需要开启完整功能'), findsOneWidget);
      ready.complete(controller);
      await tester.pumpAndSettle();
      expect(controller.stopCalls, 1);
      expect(controller.loadedScenarios.map((scenario) => scenario.id), [
        'local-audio',
      ]);
      expect(find.byKey(const ValueKey('audio-play-pause')), findsNothing);

      await coordinator.acceptPrivacy();
      await tester.pumpAndSettle();
      expect(controller.mediaItemValue?.id, 'live-audio');
      expect(find.text('Radio Paradise 直播'), findsWidgets);
    },
  );

  testWidgets(
    'a failed pending initialization after withdrawal leaves the live route blocked',
    (tester) async {
      final pending = Completer<MediaAudioController>();
      await pumpTestAdmin9App(
        tester,
        mediaAudioControllerLoader: () => pending.future,
      );
      unawaited(
        tester
            .element(find.byType(HomePage))
            .pushRoute(AudioRoute(scenarioId: 'live-audio')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final coordinator = ProviderScope.containerOf(
        tester.element(find.byType(AudioPage)),
      ).read(startupCoordinatorProvider.notifier);
      expect(await coordinator.withdrawPrivacy(), isTrue);
      pending.completeError(StateError('initialization failed'));
      await tester.pumpAndSettle();
      expect(find.text('需要开启完整功能'), findsOneWidget);
      expect(find.byKey(const ValueKey('audio-play-pause')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a mounted local page follows access changes despite a late load failure',
    (tester) async {
      final stale = Completer<void>();
      final controller = _FakeMediaAudioController(
        pendingSuccessfulLoad: stale,
      );
      addTearDown(controller.dispose);
      await pumpTestAdmin9App(
        tester,
        mediaAudioControllerLoader: () async => controller,
      );
      unawaited(
        tester
            .element(find.byType(HomePage))
            .pushRoute(AudioRoute(scenarioId: 'local-audio')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(controller.loadCalls, 1);
      final coordinator = ProviderScope.containerOf(
        tester.element(find.byType(AudioPage)),
      ).read(startupCoordinatorProvider.notifier);
      expect(await coordinator.withdrawPrivacy(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('audio-play-pause')), findsOneWidget);
      expect(find.text('Radio Paradise 直播'), findsNothing);
      stale.completeError(StateError('interrupted online load'));
      await tester.pumpAndSettle();
      expect(find.text('音频加载失败，请检查媒体源后重试。'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('audio-play-pause')));
      await tester.pumpAndSettle();
      expect(controller.playbackStateValue.playing, isTrue);
      await coordinator.acceptPrivacy();
      await tester.pumpAndSettle();
      expect(find.text('Radio Paradise 直播'), findsOneWidget);
    },
  );
}

Future<void> _openAudio(WidgetTester tester) async {
  final navigation = find.byType(FBottomNavigationBar);
  await tester.tap(find.descendant(of: navigation, matching: find.text('媒体')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('media-open-audio')));
  await tester.pumpAndSettle();
}

final class _FakeMediaAudioController implements MediaAudioController {
  _FakeMediaAudioController({
    this.failuresRemaining = 0,
    this.pendingSuccessfulLoad,
  });

  final _playbackStates = StreamController<PlaybackState>.broadcast();
  final _mediaItems = StreamController<MediaItem?>.broadcast();
  final _queues = StreamController<List<MediaItem>>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  int failuresRemaining;
  Completer<void>? pendingSuccessfulLoad;
  int loadCalls = 0;
  int stopCalls = 0;
  final List<bool> forces = [];
  List<AudioScenario> loadedScenarios = const [];
  PlaybackState _playbackState = PlaybackState();
  MediaItem? _mediaItem;
  List<MediaItem> _queue = const [];

  @override
  Stream<PlaybackState> get playbackStateStream => _playbackStates.stream;

  @override
  PlaybackState get playbackStateValue => _playbackState;

  @override
  Stream<MediaItem?> get mediaItemStream => _mediaItems.stream;

  @override
  MediaItem? get mediaItemValue => _mediaItem;

  @override
  Stream<List<MediaItem>> get queueStream => _queues.stream;

  @override
  List<MediaItem> get queueValue => _queue;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Future<void> load(
    List<AudioScenario> scenarios, {
    required String initialId,
    bool force = false,
  }) async {
    loadCalls++;
    forces.add(force);
    loadedScenarios = List.of(scenarios);
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw StateError('sensitive decoder failure');
    }
    final pending = pendingSuccessfulLoad;
    pendingSuccessfulLoad = null;
    if (pending != null) await pending.future;

    _queue = [
      for (final scenario in scenarios)
        MediaItem(
          id: scenario.id,
          title: scenario.title,
          artist: scenario.artist,
          extras: {'isLive': scenario.isLive},
        ),
    ];
    _mediaItem = _queue.singleWhere((item) => item.id == initialId);
    _queues.add(_queue);
    _mediaItems.add(_mediaItem);
    _playbackStates.add(_playbackState);
  }

  @override
  Future<void> restrictToBundled(List<AudioScenario> bundled) async {
    await stop();
    await load(bundled, initialId: bundled.first.id, force: true);
  }

  @override
  bool isLive(MediaItem? item) => item?.extras?['isLive'] == true;

  @override
  Future<void> play() async {
    _playbackState = _playbackState.copyWith(playing: true);
    _playbackStates.add(_playbackState);
  }

  @override
  Future<void> pause() async {
    _playbackState = _playbackState.copyWith(playing: false);
    _playbackStates.add(_playbackState);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    await pause();
  }

  @override
  Future<void> seek(Duration position) async => _positions.add(position);

  @override
  Future<void> setSpeed(double speed) async {
    _playbackState = _playbackState.copyWith(speed: speed);
    _playbackStates.add(_playbackState);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    _mediaItem = _queue[index];
    _mediaItems.add(_mediaItem);
  }

  @override
  Future<void> skipToNext() async {}

  @override
  Future<void> skipToPrevious() async {}

  Future<void> dispose() async {
    await _playbackStates.close();
    await _mediaItems.close();
    await _queues.close();
    await _positions.close();
  }
}
