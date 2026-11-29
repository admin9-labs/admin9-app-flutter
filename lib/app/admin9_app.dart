import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../features/media/presentation/providers/media_audio_provider.dart';
import 'appearance/app_appearance_preference.dart';
import 'appearance/app_appearance_provider.dart';
import 'appearance/app_theme_catalog.dart';
import '../features/authentication/presentation/providers/authentication_provider.dart';
import 'routing/app_router.dart';
import 'routing/app_router.gr.dart';
import 'startup/startup_state.dart';
import 'startup/startup_provider.dart';

class Admin9App extends ConsumerStatefulWidget {
  const Admin9App({super.key});

  @override
  ConsumerState<Admin9App> createState() => _Admin9AppState();
}

class _Admin9AppState extends ConsumerState<Admin9App>
    with WidgetsBindingObserver {
  final AppRouter _router = AppRouter();
  bool _sessionRestored = false;
  Future<void>? _sessionClearing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final coordinator = ref.read(startupCoordinatorProvider.notifier);
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      coordinator.handleBackgrounded();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(coordinator.refreshCampaign());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(startupCoordinatorProvider, (previous, next) {
      if (next.phase == StartupPhase.ready &&
          next.accessMode == AccessMode.limited &&
          (previous?.phase != StartupPhase.ready ||
              previous?.accessMode != AccessMode.limited)) {
        _sessionRestored = false;
        _sessionClearing = ref.read(authenticationProvider.notifier).logout();
      }
      if (!_sessionRestored &&
          next.phase == StartupPhase.ready &&
          next.accessMode == AccessMode.full) {
        _sessionRestored = true;
        unawaited(_restoreSession());
      }
    });
    ref.watch(mediaAudioAccessCoordinatorProvider);
    final preference =
        ref.watch(appAppearanceProvider).value?.preference ??
        AppAppearancePreference.defaults;
    final themes = AppThemeCatalog.resolve(
      preset: preference.preset,
      fontSize: preference.fontSize,
      radius: preference.radius,
    );

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => context.tr('app.name'),
      locale: context.locale,
      supportedLocales: context.supportedLocales,
      localizationsDelegates: [
        ...context.localizationDelegates,
        ...GlobalMaterialLocalizations.delegates,
        FLocalizations.delegate,
      ],
      routerConfig: _router.config(
        rebuildStackOnDeepLink: true,
        deepLinkBuilder: (deepLink) {
          if (deepLink.path == '/') {
            return DeepLink([StartupGateRoute()]);
          }
          return DeepLink([
            StartupGateRoute(
              launchReason: LaunchReason.deepLink,
              initialPath: deepLink.path,
            ),
          ]);
        },
      ),
      theme: themes.lightMaterial,
      darkTheme: themes.darkMaterial,
      themeMode: switch (preference.brightness) {
        AppBrightnessPreference.system => ThemeMode.system,
        AppBrightnessPreference.light => ThemeMode.light,
        AppBrightnessPreference.dark => ThemeMode.dark,
      },
      builder: (context, child) {
        final theme = Theme.brightnessOf(context) == Brightness.light
            ? themes.light
            : themes.dark;
        final toasterBottomOffset =
            (96 - MediaQuery.viewPaddingOf(context).bottom)
                .clamp(48, 96)
                .toDouble();
        return FTheme(
          data: theme,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: theme.colors.systemOverlayStyle,
            child: FToaster(
              style: .delta(
                padding: .add(EdgeInsets.only(bottom: toasterBottomOffset)),
              ),
              child: FTooltipGroup(child: child ?? const SizedBox.shrink()),
            ),
          ),
        );
      },
    );
  }

  Future<void> _restoreSession() async {
    if (_sessionClearing case final clearing?) await clearing;
    if (!mounted) return;
    final startup = ref.read(startupCoordinatorProvider);
    if (startup.phase != StartupPhase.ready ||
        startup.accessMode != AccessMode.full) {
      _sessionRestored = false;
      return;
    }
    if (ref.read(authenticationProvider).errorCode == 'logout_failed') return;
    await ref.read(authenticationProvider.notifier).restore();
  }
}
