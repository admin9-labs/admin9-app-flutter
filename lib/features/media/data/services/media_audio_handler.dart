import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../models/media_scenario.dart';
import 'media_audio_controller.dart';
import 'media_audio_policy.dart';

final class MediaAudioHandler extends BaseAudioHandler
    with SeekHandler
    implements MediaAudioController {
  MediaAudioHandler({required this.hasFullAccess, AudioPlayer? player})
    : _player = player ?? AudioPlayer(handleInterruptions: false) {
    _subscriptions.add(
      _player.playbackEventStream.listen(
        (_) {
          if (_canPlay) playbackState.add(_playbackState());
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!_canPlay) return;
          playbackState.add(
            playbackState.value.copyWith(
              processingState: AudioProcessingState.error,
              errorMessage: error.toString(),
            ),
          );
        },
      ),
    );
    _subscriptions.add(
      _player.currentIndexStream.listen((index) {
        final items = queue.value;
        if (_canPlay && index != null && index >= 0 && index < items.length) {
          mediaItem.add(items[index].copyWith(duration: _player.duration));
        }
      }),
    );
    unawaited(_configureAudioSession());
  }

  final bool Function() hasFullAccess;
  final AudioPlayer _player;
  int _generation = 0;
  Future<void>? _restriction;
  bool _containsRestricted = false;
  bool get _canPlay =>
      _loadedSignature != null && (!_containsRestricted || hasFullAccess());
  final List<StreamSubscription<Object?>> _subscriptions = [];
  final MediaAudioPolicy _policy = MediaAudioPolicy();
  String? _loadedSignature;

  @override
  Stream<PlaybackState> get playbackStateStream => playbackState;

  @override
  PlaybackState get playbackStateValue => playbackState.value;

  @override
  Stream<MediaItem?> get mediaItemStream => mediaItem;

  @override
  MediaItem? get mediaItemValue => mediaItem.value;

  @override
  Stream<List<MediaItem>> get queueStream => queue;

  @override
  List<MediaItem> get queueValue => queue.value;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Future<void> load(
    List<AudioScenario> scenarios, {
    required String initialId,
    bool force = false,
  }) async {
    // A mounted page can request its new catalog while withdrawal is stopping
    // the native player. Finish removing the old sources before that load.
    final restriction = _restriction;
    if (restriction != null) await restriction;
    await _load(scenarios, initialId: initialId, force: force);
  }

  Future<void> _load(
    List<AudioScenario> scenarios, {
    required String initialId,
    required bool force,
  }) async {
    if (!hasFullAccess()) {
      scenarios = scenarios
          .where((s) => s.access == MediaScenarioAccess.limited)
          .toList();
    }
    final signature = scenarios.map((item) => item.id).join('|');
    final initialIndex = scenarios.indexWhere((item) => item.id == initialId);
    if (initialIndex < 0) {
      throw ArgumentError.value(
        initialId,
        'initialId',
        'Unknown audio scenario',
      );
    }
    if (!force && _loadedSignature == signature) {
      if (initialIndex != _player.currentIndex) {
        await skipToQueueItem(initialIndex);
      }
      return;
    }
    final items = [
      for (final scenario in scenarios)
        MediaItem(
          id: scenario.id,
          title: scenario.title,
          artist: scenario.artist,
          album: 'Admin9 媒体中心',
          extras: {'location': scenario.location, 'isLive': scenario.isLive},
        ),
    ];
    final sources = [
      for (final scenario in scenarios)
        if (scenario.location.startsWith('assets/'))
          AudioSource.asset(scenario.location)
        else
          AudioSource.uri(Uri.parse(scenario.location)),
    ];
    final generation = ++_generation;
    _clearPublishedQueue(AudioProcessingState.loading);
    _containsRestricted = scenarios.any(
      (s) => s.access == MediaScenarioAccess.full,
    );
    try {
      await _player.setAudioSources(sources, initialIndex: initialIndex);
    } on Object {
      if (generation != _generation) return;
      playbackState.add(
        PlaybackState(processingState: AudioProcessingState.error),
      );
      rethrow;
    }
    if (generation != _generation ||
        (_containsRestricted && !hasFullAccess())) {
      return;
    }
    queue.add(items);
    _loadedSignature = signature;
    final index = _player.currentIndex ?? initialIndex;
    mediaItem.add(items[index].copyWith(duration: _player.duration));
    playbackState.add(_playbackState());
  }

  @override
  Future<void> restrictToBundled(List<AudioScenario> bundled) =>
      _restriction ??= _replaceWithBundled(bundled).whenComplete(() {
        _restriction = null;
      });

  Future<void> _replaceWithBundled(List<AudioScenario> bundled) async {
    ++_generation;
    _clearPublishedQueue(AudioProcessingState.idle);
    try {
      await stop();
    } finally {
      if (bundled.isEmpty) {
        await _player.clearAudioSources();
      } else {
        try {
          await _load(bundled, initialId: bundled.first.id, force: true);
        } on Object {
          // stop() retains the native playlist. Drop it even if preparing
          // the replacement failed so a later resume cannot reuse it.
          await _player.clearAudioSources();
          rethrow;
        }
      }
    }
  }

  void _clearPublishedQueue(AudioProcessingState state) {
    _loadedSignature = null;
    queue.add([]);
    mediaItem.add(null);
    playbackState.add(PlaybackState(processingState: state));
  }

  @override
  bool isLive(MediaItem? item) => item?.extras?['isLive'] == true;

  @override
  Future<void> play() async {
    if (!_canPlay) return;
    final generation = _generation;
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: _player.currentIndex);
    }
    if (_canPlay && generation == _generation) await _player.play();
  }

  @override
  Future<void> pause() async {
    _policy.userPauseOrNoisy();
    await _player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_canPlay) await _player.seek(position);
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> skipToQueueItem(int index) async {
    if (!_canPlay || index < 0 || index >= queue.value.length) return;
    final generation = _generation;
    await _player.seek(Duration.zero, index: index);
    if (generation != _generation || !_canPlay) return;
    mediaItem.add(queue.value[index].copyWith(duration: _player.duration));
  }

  @override
  Future<void> skipToNext() async {
    final index = _policy.nextIndex(
      current: _player.currentIndex,
      length: queue.value.length,
    );
    if (index != null) await skipToQueueItem(index);
  }

  @override
  Future<void> skipToPrevious() async {
    final index = _policy.previousIndex(
      current: _player.currentIndex,
      length: queue.value.length,
    );
    if (index != null) await skipToQueueItem(index);
  }

  @override
  Future<void> stop() async {
    _policy.userPauseOrNoisy();
    await _player.stop();
    await super.stop();
  }

  Future<void> _configureAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _subscriptions.add(
      session.interruptionEventStream.listen((event) async {
        final kind = switch (event.type) {
          AudioInterruptionType.duck => MediaAudioInterruptionKind.duck,
          AudioInterruptionType.pause => MediaAudioInterruptionKind.pause,
          AudioInterruptionType.unknown => MediaAudioInterruptionKind.unknown,
        };
        final action = event.begin
            ? _policy.begin(kind, playing: _player.playing)
            : _policy.end(kind);
        await _applyPolicyAction(action);
      }),
    );
    _subscriptions.add(
      session.becomingNoisyEventStream.listen((_) async {
        await _applyPolicyAction(_policy.userPauseOrNoisy());
      }),
    );
  }

  Future<void> _applyPolicyAction(MediaAudioPolicyAction action) async {
    switch (action) {
      case MediaAudioPolicyAction.none:
        return;
      case MediaAudioPolicyAction.duck:
        await _player.setVolume(0.35);
      case MediaAudioPolicyAction.pause:
        await _player.pause();
      case MediaAudioPolicyAction.restoreVolume:
        await _player.setVolume(1);
      case MediaAudioPolicyAction.resume:
        await play();
    }
  }

  PlaybackState _playbackState() => PlaybackState(
    controls: [
      MediaControl.skipToPrevious,
      if (_player.playing) MediaControl.pause else MediaControl.play,
      MediaControl.skipToNext,
    ],
    systemActions: isLive(mediaItem.value)
        ? const {}
        : const {MediaAction.seek},
    androidCompactActionIndices: const [0, 1, 2],
    processingState: switch (_player.processingState) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    },
    playing:
        _player.playing && _player.processingState != ProcessingState.completed,
    updatePosition: _player.position,
    bufferedPosition: _player.bufferedPosition,
    speed: _player.speed,
    queueIndex: _player.currentIndex,
  );
}
