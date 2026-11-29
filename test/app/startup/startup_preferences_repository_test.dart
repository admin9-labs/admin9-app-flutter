import 'dart:convert';

import 'package:admin9_app_flutter/app/startup/startup_preferences.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences_repository.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late SharedPreferencesAsyncPlatform? previousPlatform;
  late SharedPreferencesStartupRepository repository;

  setUp(() {
    previousPlatform = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    repository = SharedPreferencesStartupRepository(
      StartupPreferencesService(SharedPreferencesAsync()),
    );
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = previousPlatform;
  });

  test(
    'persists versioned consent, onboarding, and exposure timestamps',
    () async {
      final acceptedAt = DateTime.utc(2026, 9, 1, 8);
      final exposure = DateTime.utc(2026, 9, 1, 9);
      await repository.save(
        StartupPreferences(
          privacyConsent: PrivacyConsentRecord(
            policyId: currentPrivacyPolicyId,
            policyVersion: currentPrivacyPolicyVersion,
            acceptedAt: acceptedAt,
          ),
          onboardingVersion: 3,
          exposures: {
            'campaign:creative': [exposure],
          },
        ),
      );

      final restored = await repository.load();

      expect(restored.privacyConsent?.isCurrent, isTrue);
      expect(restored.privacyConsent?.acceptedAt, acceptedAt);
      expect(restored.onboardingVersion, 3);
      expect(restored.exposures['campaign:creative'], [exposure]);
    },
  );

  test('treats corrupt and legacy unversioned values as no consent', () async {
    final preferences = SharedPreferencesAsync();
    await preferences.setString(
      StartupPreferencesService.key,
      '{"privacyConsent":true,"onboardingVersion":"done"}',
    );

    final restored = await repository.load();

    expect(restored.privacyConsent, isNull);
    expect(restored.onboardingVersion, isNull);
    expect(restored.exposures, isEmpty);
  });

  test(
    'missing or corrupt consent fields preserve unrelated startup data',
    () async {
      final valid = {
        'policyId': currentPrivacyPolicyId,
        'policyVersion': currentPrivacyPolicyVersion,
        'acceptedAt': '2026-09-01T08:00:00.000Z',
      };
      for (final record in [
        for (final key in valid.keys) Map.of(valid)..remove(key),
        {...valid, 'policyId': false},
        {...valid, 'policyVersion': '2'},
        {...valid, 'acceptedAt': 0},
        {...valid, 'acceptedAt': 'invalid'},
        {...valid, 'acceptedAt': '2026-02-31T08:00:00.000Z'},
      ]) {
        await SharedPreferencesAsync().setString(
          StartupPreferencesService.key,
          jsonEncode({
            'privacyConsent': record,
            'onboardingVersion': 1,
            'exposures': {
              'campaign': ['2026-09-02T08:00:00.000Z'],
            },
          }),
        );
        final restored = await repository.load();
        expect(restored.privacyConsent, isNull, reason: '$record');
        expect(restored.onboardingVersion, 1);
        expect(restored.exposures['campaign'], [DateTime.utc(2026, 9, 2, 8)]);
      }
    },
  );
}
