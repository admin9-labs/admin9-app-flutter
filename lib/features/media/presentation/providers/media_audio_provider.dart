import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/startup/startup_provider.dart';
import '../../../../app/startup/startup_state.dart';
import '../../data/services/media_audio_controller.dart';
import '../../data/services/media_audio_handler.dart';
import 'media_scenario_provider.dart';

// audio_service permits one registration per Dart isolate, including failures.
final mediaAudioService = AudioService.init<SwitchAudioHandler>(
  builder: SwitchAudioHandler.new,
  config: const AudioServiceConfig(
    androidNotificationChannelId: 'dev.admin9.starter.audio',
    androidNotificationChannelName: '媒体播放',
    androidNotificationOngoing: false,
  ),
);

final mediaAudioControllerProvider = FutureProvider<MediaAudioController>((
  ref,
) async {
  final service = await mediaAudioService;
  final handler = MediaAudioHandler(
    hasFullAccess: () =>
        ref.read(startupCoordinatorProvider).accessMode == AccessMode.full,
  );
  service.inner = handler;
  return handler;
}, retry: (_, _) => null);

final mediaAudioAccessCoordinatorProvider = Provider<void>((ref) {
  ref.listen(startupCoordinatorProvider.select((state) => state.accessMode), (
    previous,
    next,
  ) {
    if (previous == AccessMode.limited ||
        next != AccessMode.limited ||
        !ref.exists(mediaAudioControllerProvider)) {
      return;
    }
    Future<void> restrictAudio() async {
      final initialization = ref.read(mediaAudioControllerProvider);
      if (initialization.hasError) return;
      final MediaAudioController controller;
      if (initialization.value case final initialized?) {
        controller = initialized;
      } else {
        try {
          controller = await ref.read(mediaAudioControllerProvider.future);
        } on Object {
          // AudioPage handles initialization failures; no handler was created.
          return;
        }
        if (!ref.mounted ||
            ref.read(startupCoordinatorProvider).accessMode !=
                AccessMode.limited) {
          return;
        }
      }
      final bundled = ref
          .read(mediaScenarioRepositoryProvider)
          .load()
          .visibleFor(fullAccess: false)
          .audio;
      await controller.restrictToBundled(bundled);
    }

    unawaited(
      restrictAudio().catchError((Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack, library: 'media'),
        );
      }),
    );
  });
});
