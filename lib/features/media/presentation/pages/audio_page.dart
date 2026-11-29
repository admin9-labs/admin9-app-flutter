import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../../../app/routing/app_router.gr.dart';
import '../../../../app/startup/startup_provider.dart';
import '../../../../shared/ui/error_state_view.dart';
import '../../../../shared/ui/loading_state_view.dart';
import '../../../../shared/ui/responsive_page_body.dart';
import '../../data/models/media_scenario.dart';
import '../../data/services/media_audio_controller.dart';
import '../providers/media_audio_provider.dart';
import '../providers/media_scenario_provider.dart';

@RoutePage()
class AudioPage extends ConsumerStatefulWidget {
  const AudioPage({super.key, required this.scenarioId});

  final String scenarioId;

  @override
  ConsumerState<AudioPage> createState() => _AudioPageState();
}

class _AudioPageState extends ConsumerState<AudioPage> {
  (MediaAudioController, MediaCatalog, String)? _connection;
  Object? _loadError;
  bool _loading = true;
  bool _loadInProgress = false;
  int _loadGeneration = 0;

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(mediaScenarioCatalogProvider);
    final completeCatalog = ref.watch(mediaScenarioRepositoryProvider).load();
    final scenario = catalog.audioById(widget.scenarioId);
    final consentRequired =
        scenario == null &&
        completeCatalog.audioById(widget.scenarioId)?.access ==
            MediaScenarioAccess.full;
    if (scenario == null && _connection != null) {
      _connection = null;
      _loadGeneration++;
    }
    final child = scenario == null
        ? ResponsivePageBody(
            children: [
              ErrorStateView(
                title: context.tr(
                  consentRequired
                      ? 'media.consent_required_title'
                      : 'media.scenario_unavailable_title',
                ),
                message: context.tr(
                  consentRequired
                      ? 'media.consent_required_message'
                      : 'media.scenario_unavailable_message',
                ),
                retryLabel: context.tr('home.enable_full'),
                onRetry: consentRequired ? _reviewPrivacy : null,
              ),
            ],
          )
        : _audio(context, catalog);
    return FScaffold(
      childPad: false,
      header: FHeader.nested(
        title: Text(context.tr('media.audio.title')),
        prefixes: [FHeaderAction.back(onPress: context.maybePop)],
      ),
      child: child,
    );
  }

  Widget _audio(BuildContext context, MediaCatalog catalog) {
    final controller = ref.watch(mediaAudioControllerProvider);
    return controller.when(
      data: (controller) {
        _connect(controller, catalog);
        return ResponsivePageBody(children: _content(context, controller));
      },
      error: (error, stackTrace) => ErrorStateView(
        title: context.tr('common.error_title'),
        message: context.tr('media.audio.service_unavailable'),
      ),
      loading: () => LoadingStateView(label: context.tr('common.loading')),
    );
  }

  void _connect(MediaAudioController controller, MediaCatalog catalog) {
    final connection = (controller, catalog, widget.scenarioId);
    if (_connection == connection) return;
    _connection = connection;
    _loading = true;
    _loadInProgress = false;
    _loadError = null;
    final generation = ++_loadGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _loadGeneration) unawaited(_load());
    });
  }

  Future<void> _load({bool force = false}) async {
    final connection = _connection;
    if (connection == null || _loadInProgress) return;
    final (controller, catalog, initialId) = connection;
    _loadInProgress = true;
    final generation = _loadGeneration;
    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      await controller.load(catalog.audio, initialId: initialId, force: force);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _loadInProgress = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loadError = error;
        _loading = false;
        _loadInProgress = false;
      });
    }
  }

  List<Widget> _content(BuildContext context, MediaAudioController controller) {
    if (_loading) {
      return [LoadingStateView(label: context.tr('common.loading'))];
    }
    if (_loadError != null) {
      return [
        ErrorStateView(
          title: context.tr('common.error_title'),
          message: context.tr('media.audio.load_failed'),
          retryLabel: context.tr('common.retry'),
          onRetry: () => _load(force: true),
        ),
      ];
    }

    return [
      StreamBuilder<PlaybackState>(
        stream: controller.playbackStateStream,
        initialData: controller.playbackStateValue,
        builder: (context, playbackSnapshot) => StreamBuilder<MediaItem?>(
          stream: controller.mediaItemStream,
          initialData: controller.mediaItemValue,
          builder: (context, itemSnapshot) => _player(
            context,
            controller,
            playbackSnapshot.data!,
            itemSnapshot.data,
          ),
        ),
      ),
      Text(
        context.tr('media.audio.queue'),
        style: FTheme.of(context).typography.body.lg,
      ),
      StreamBuilder<List<MediaItem>>(
        stream: controller.queueStream,
        initialData: controller.queueValue,
        builder: (context, snapshot) => FItemGroup(
          divider: .indented,
          children: [
            for (var index = 0; index < snapshot.data!.length; index++)
              FItem(
                key: ValueKey('audio-queue-$index'),
                prefix: Icon(
                  controller.isLive(snapshot.data![index])
                      ? FLucideIcons.radio
                      : FLucideIcons.music,
                ),
                title: Text(snapshot.data![index].title),
                subtitle: Text(snapshot.data![index].artist ?? ''),
                suffix:
                    controller.mediaItemValue?.id == snapshot.data![index].id
                    ? const Icon(FLucideIcons.volume2)
                    : const Icon(FLucideIcons.chevronRight),
                onPress: () async {
                  final generation = _loadGeneration;
                  await controller.skipToQueueItem(index);
                  if (mounted &&
                      _connection != null &&
                      generation == _loadGeneration) {
                    await controller.play();
                  }
                },
              ),
          ],
        ),
      ),
    ];
  }

  Widget _player(
    BuildContext context,
    MediaAudioController handler,
    PlaybackState state,
    MediaItem? item,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      Text(
        item?.title ?? '准备音频',
        style: FTheme.of(context).typography.display.sm,
      ),
      Text(item?.artist ?? '', style: FTheme.of(context).typography.body.sm),
      if (state.processingState == AudioProcessingState.loading ||
          state.processingState == AudioProcessingState.buffering)
        Semantics(
          liveRegion: true,
          child: Row(
            spacing: 8,
            children: [
              FCircularProgress(size: .sm),
              Text(context.tr('media.buffering')),
            ],
          ),
        ),
      if (state.processingState == AudioProcessingState.error)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(context.tr('media.audio.playback_failed')),
            FButton(
              key: const ValueKey('audio-retry'),
              variant: .outline,
              mainAxisSize: MainAxisSize.min,
              onPress: () => _load(force: true),
              child: Text(context.tr('common.retry')),
            ),
          ],
        ),
      if (handler.isLive(item))
        Text(context.tr('media.live_no_seek'))
      else
        StreamBuilder<Duration>(
          stream: handler.positionStream,
          initialData: state.updatePosition,
          builder: (context, snapshot) {
            final duration = item?.duration ?? Duration.zero;
            final position = snapshot.data! > duration
                ? duration
                : snapshot.data!;
            final ratio = duration == Duration.zero
                ? 0.0
                : (position.inMilliseconds / duration.inMilliseconds).clamp(
                    0.0,
                    1.0,
                  );
            return FSlider(
              key: const ValueKey('audio-progress'),
              enabled: duration > Duration.zero,
              control: .liftedContinuous(
                value: FSliderValue(max: ratio),
                stepPercentage: 0.001,
                onChange: (next) => handler.seek(
                  Duration(
                    milliseconds: (duration.inMilliseconds * next.max).round(),
                  ),
                ),
              ),
            );
          },
        ),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          FButton.icon(
            variant: .outline,
            semanticsLabel: context.tr('media.audio.previous'),
            onPress: handler.skipToPrevious,
            child: const Icon(FLucideIcons.skipBack),
          ),
          FButton.icon(
            key: const ValueKey('audio-play-pause'),
            semanticsLabel: state.playing ? '暂停音频' : '播放音频',
            onPress: state.playing ? handler.pause : handler.play,
            child: Icon(state.playing ? FLucideIcons.pause : FLucideIcons.play),
          ),
          FButton.icon(
            variant: .outline,
            semanticsLabel: context.tr('media.audio.next'),
            onPress: handler.skipToNext,
            child: const Icon(FLucideIcons.skipForward),
          ),
        ],
      ),
      if (!handler.isLive(item))
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final speed in [1.0, 1.5, 2.0])
              FButton(
                variant: state.speed == speed ? .primary : .outline,
                mainAxisSize: MainAxisSize.min,
                onPress: () => handler.setSpeed(speed),
                child: Text('${speed}x'),
              ),
          ],
        ),
    ],
  );

  void _reviewPrivacy() {
    ref.read(startupCoordinatorProvider.notifier).requestPrivacyReview();
    context.router.root.replaceAll([StartupGateRoute(reviewPrivacy: true)]);
  }
}
