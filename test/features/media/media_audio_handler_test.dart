import 'dart:async';

import 'package:admin9_app_flutter/features/media/data/repositories/local_media_scenario_repository.dart';
import 'package:admin9_app_flutter/features/media/data/services/media_audio_handler.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = const LocalMediaScenarioRepository().load();
  final all = catalog.audio;
  final bundled = catalog.visibleFor(fullAccess: false).audio;
  late _Player player;
  late MediaAudioHandler handler;
  late bool fullAccess;

  setUp(() {
    fullAccess = true;
    player = _Player();
    handler = MediaAudioHandler(
      hasFullAccess: () => fullAccess,
      player: player,
    );
  });
  tearDown(() => player.events.close());

  test('a late online load cannot republish or play the old queue', () async {
    final oldLoad = player.nextLoad = Completer<void>();
    final pending = handler.load(all, initialId: 'live-audio');
    expect(player.sources.last.scheme, 'https');

    fullAccess = false;
    await handler.restrictToBundled(bundled);
    oldLoad.complete();
    await pending;

    player.events.add(PlaybackEvent(currentIndex: 1));
    expect(handler.playbackStateValue.queueIndex, 0);
    expect(handler.queueValue.map((item) => item.id), ['local-audio']);
    expect(handler.mediaItemValue?.id, 'local-audio');
    await handler.click(MediaButton.next);
    await handler.skipToQueueItem(1);
    await handler.click();
    expect(player.seeks, isEmpty);
    expect(player.played.single.scheme, 'asset');
    await expectLater(
      handler.load(all, initialId: 'live-audio'),
      throwsArgumentError,
    );
    expect(player.loadCount, 2);
  });

  test(
    'system controls cannot resume or seek while withdrawal is pending',
    () async {
      await handler.load(all, initialId: 'live-audio');
      await handler.play();
      expect(player.played.single.scheme, 'https');
      fullAccess = false;
      await handler.play();
      await handler.seek(const Duration(seconds: 2));
      expect(player.played, hasLength(1));
      expect(player.seeks, isEmpty);
      final stop = player.pendingStop = Completer<void>();
      final withdrawal = handler.restrictToBundled(bundled);
      final local = handler.load(all, initialId: 'local-audio');

      player.events.add(PlaybackEvent(currentIndex: 1));
      await handler.click();
      await handler.click(MediaButton.previous);
      await handler.skipToQueueItem(1);
      expect(handler.queueValue, isEmpty);
      expect(handler.mediaItemValue, isNull);
      expect(handler.playbackStateValue.controls, isEmpty);
      expect(handler.playbackStateValue.playing, isFalse);
      expect(player.played, hasLength(1));
      expect(player.seeks, isEmpty);
      expect(player.loadCount, 1);

      stop.complete();
      await withdrawal;
      await local;
      expect(player.loadCount, 2);
      await handler.click();
      expect(player.played.last.scheme, 'asset');
    },
  );

  test(
    'late seek and completed-track restart lose authority on withdrawal',
    () async {
      await handler.load(all, initialId: 'live-audio');
      final oldSkip = player.nextSeek = Completer<void>();
      final pendingSkip = handler.skipToQueueItem(1);
      player.processingState = ProcessingState.completed;
      final oldRestart = player.nextSeek = Completer<void>();
      final pendingRestart = handler.play();
      fullAccess = false;
      await handler.restrictToBundled(bundled);
      oldSkip.complete();
      oldRestart.complete();
      await Future.wait([pendingSkip, pendingRestart]);

      expect(handler.mediaItemValue?.id, 'local-audio');
      expect(player.played, isEmpty);
    },
  );

  test(
    'a failed stop still replaces the native playlist with bundled audio',
    () async {
      await handler.load(all, initialId: 'live-audio');
      fullAccess = false;
      player.failStop = true;
      await expectLater(handler.restrictToBundled(bundled), throwsStateError);
      expect(handler.mediaItemValue?.id, 'local-audio');
      await handler.play();
      expect(player.played.single.scheme, 'asset');
    },
  );

  test(
    'failed replacement clears retained sources and local playback can retry',
    () async {
      await handler.load(all, initialId: 'live-audio');
      fullAccess = false;
      player.failLoad = true;
      await expectLater(handler.restrictToBundled(bundled), throwsStateError);
      expect(player.sources, isEmpty);
      expect(handler.mediaItemValue, isNull);
      expect(handler.queueValue, isEmpty);
      await handler.click();
      await handler.click(MediaButton.next);
      expect(player.played, isEmpty);

      player.failLoad = false;
      await handler.load(all, initialId: 'local-audio', force: true);
      await handler.click();
      expect(player.played.single.scheme, 'asset');
      expect(handler.mediaItemValue?.id, 'local-audio');
    },
  );
}

// just_audio replaces the playlist on invocation. Its native load and seek
// futures can settle after the next operation has already taken effect.
final class _Player extends Fake implements AudioPlayer {
  final events = StreamController<PlaybackEvent>.broadcast(sync: true);
  final played = <Uri>[];
  final seeks = <Duration?>[];
  List<Uri> sources = [];
  int loadCount = 0;
  Completer<void>? nextLoad;
  Completer<void>? nextSeek;
  Completer<void>? pendingStop;
  bool failStop = false;
  bool failLoad = false;

  @override
  int? currentIndex;
  @override
  bool playing = false;
  @override
  ProcessingState processingState = ProcessingState.ready;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration => const Duration(seconds: 5);
  @override
  Duration get bufferedPosition => Duration.zero;
  @override
  double get speed => 1;
  @override
  Stream<PlaybackEvent> get playbackEventStream => events.stream;
  @override
  Stream<int?> get currentIndexStream =>
      events.stream.map((e) => e.currentIndex);

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    loadCount++;
    if (failLoad) throw StateError('replacement failed');
    sources = audioSources.cast<UriAudioSource>().map((s) => s.uri).toList();
    currentIndex = initialIndex;
    processingState = ProcessingState.ready;
    final pending = nextLoad;
    nextLoad = null;
    if (pending != null) await pending.future;
    return duration;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    seeks.add(position);
    currentIndex = index ?? currentIndex;
    final pending = nextSeek;
    nextSeek = null;
    if (pending != null) await pending.future;
  }

  @override
  Future<void> play() async {
    played.add(sources[currentIndex!]);
    playing = true;
  }

  @override
  Future<void> stop() async {
    if (failStop) throw StateError('stop failed');
    playing = false;
    await pendingStop?.future;
  }

  @override
  Future<void> clearAudioSources() async {
    sources = [];
    currentIndex = null;
  }
}
