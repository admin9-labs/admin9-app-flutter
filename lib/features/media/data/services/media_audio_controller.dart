import 'package:audio_service/audio_service.dart';

import '../models/media_scenario.dart';

abstract interface class MediaAudioController {
  Stream<PlaybackState> get playbackStateStream;

  PlaybackState get playbackStateValue;

  Stream<MediaItem?> get mediaItemStream;

  MediaItem? get mediaItemValue;

  Stream<List<MediaItem>> get queueStream;

  List<MediaItem> get queueValue;

  Stream<Duration> get positionStream;

  Future<void> load(
    List<AudioScenario> scenarios, {
    required String initialId,
    bool force = false,
  });

  Future<void> restrictToBundled(List<AudioScenario> bundled);

  bool isLive(MediaItem? item);

  Future<void> play();

  Future<void> pause();

  Future<void> stop();

  Future<void> seek(Duration position);

  Future<void> setSpeed(double speed);

  Future<void> skipToQueueItem(int index);

  Future<void> skipToNext();

  Future<void> skipToPrevious();
}
