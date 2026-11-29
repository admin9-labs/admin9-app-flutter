import 'package:admin9_app_flutter/app/page_configuration/page_configuration.dart';
import 'package:admin9_app_flutter/app/page_configuration/page_configuration_provider.dart';

import 'dart:convert';
import 'dart:io';

import 'package:admin9_app_flutter/app/admin9_app.dart';
import 'package:admin9_app_flutter/app/appearance/app_appearance_preference.dart';
import 'package:admin9_app_flutter/app/appearance/app_appearance_provider.dart';
import 'package:admin9_app_flutter/app/appearance/app_appearance_repository.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences_repository.dart';
import 'package:admin9_app_flutter/app/startup/startup_provider.dart';
import 'package:admin9_app_flutter/features/authentication/domain/authentication_gateway.dart';
import 'package:admin9_app_flutter/features/authentication/presentation/providers/authentication_provider.dart';
import 'package:admin9_app_flutter/features/media/data/services/media_audio_controller.dart';
import 'package:admin9_app_flutter/features/media/presentation/providers/media_audio_provider.dart';
import 'package:admin9_app_flutter/features/startup_ad/data/repositories/startup_ad_repository.dart';
import 'package:admin9_app_flutter/features/startup_ad/presentation/providers/startup_ad_provider.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_authentication.dart';

Future<void> pumpTestAdmin9App(
  WidgetTester tester, {
  AppAppearanceRepository? repository,
  StartupPreferencesRepository? startupRepository,
  AuthenticationGateway authenticationGateway =
      const TestAuthenticationGateway(),
  StartupAdRepository? startupAdRepository,
  PageConfiguration? pageConfiguration,
  Object? configurationError,
  Future<MediaAudioController> Function()? mediaAudioControllerLoader,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  await EasyLocalization.ensureInitialized();
  final translations = jsonDecode(
    File('assets/translations/zh-CN.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    EasyLocalization(
      supportedLocales: const [Locale('zh', 'CN')],
      fallbackLocale: const Locale('zh', 'CN'),
      startLocale: const Locale('zh', 'CN'),
      path: 'assets/translations',
      assetLoader: _InMemoryAssetLoader(translations),
      saveLocale: false,
      child: ProviderScope(
        overrides: [
          pageConfigurationProvider.overrideWith((ref) async {
            if (configurationError != null) throw configurationError;
            return pageConfiguration ??
                PageConfiguration.fromJson(
                  jsonDecode(
                    File('assets/config/page_configuration.json')
                        .readAsStringSync(),
                  ),
                )!;
          }),
          appAppearanceRepositoryProvider.overrideWithValue(
            repository ?? FakeAppAppearanceRepository(),
          ),
          startupPreferencesRepositoryProvider.overrideWithValue(
            startupRepository ?? FakeCompletedStartupRepository(),
          ),
          startupAdRepositoryProvider.overrideWithValue(
            startupAdRepository ?? const DisabledStartupAdRepository(),
          ),
          authenticationGatewayProvider.overrideWithValue(
            authenticationGateway,
          ),
          if (mediaAudioControllerLoader != null)
            mediaAudioControllerProvider.overrideWith(
              (ref) => mediaAudioControllerLoader(),
            ),
        ],
        child: const Admin9App(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final class FakeCompletedStartupRepository
    implements StartupPreferencesRepository {
  FakeCompletedStartupRepository({StartupPreferences? preferences})
    : value =
          preferences ??
          StartupPreferences(
            privacyConsent: PrivacyConsentRecord(
              policyId: currentPrivacyPolicyId,
              policyVersion: currentPrivacyPolicyVersion,
              acceptedAt: DateTime.utc(2026, 9, 1),
            ),
            onboardingVersion: currentOnboardingVersion,
          );

  StartupPreferences value;

  @override
  Future<StartupPreferences> load() async => value;

  @override
  Future<void> save(StartupPreferences preferences) async {
    value = preferences;
  }
}

final class _InMemoryAssetLoader extends AssetLoader {
  const _InMemoryAssetLoader(this.translations);

  final Map<String, dynamic> translations;

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map.of(translations);
}

final class FakeAppAppearanceRepository implements AppAppearanceRepository {
  FakeAppAppearanceRepository({
    this.preference = AppAppearancePreference.defaults,
    this.loadError,
    this.saveError,
  });

  AppAppearancePreference preference;
  Object? loadError;
  Object? saveError;
  int loadCalls = 0;
  final List<AppAppearancePreference> savedPreferences = [];

  @override
  Future<AppAppearancePreference> load() async {
    loadCalls++;
    if (loadError case final error?) {
      throw error;
    }
    return preference;
  }

  @override
  Future<void> save(AppAppearancePreference value) async {
    savedPreferences.add(value);
    if (saveError case final error?) {
      throw error;
    }
    preference = value;
  }
}
