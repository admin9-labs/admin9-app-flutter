import 'dart:convert';

import 'package:admin9_app_flutter/app/admin9_app.dart';
import 'package:admin9_app_flutter/app/session/session_store.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences_repository.dart';
import 'package:admin9_app_flutter/app/startup/startup_preferences_service.dart';
import 'package:admin9_app_flutter/app/startup/startup_provider.dart';
import 'package:admin9_app_flutter/app/startup/startup_state.dart';
import 'package:admin9_app_flutter/features/authentication/data/local_authentication_gateway.dart';
import 'package:admin9_app_flutter/features/authentication/presentation/providers/authentication_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import '../support/test_admin9_app.dart';

void main() {
  const originalSession =
      '{"accountId":"old-account","identifier":"existing-user"}';
  final oldConsent = jsonEncode({
    'privacyConsent': {
      'policyVersion': 1,
      'acceptedAt': '2026-09-01T08:00:00.000Z',
    },
    'onboardingVersion': currentOnboardingVersion,
  });
  late _UpgradeStorage storage;
  late SharedPreferencesStartupRepository repository;

  setUp(() {
    final previous = SharedPreferencesAsyncPlatform.instance;
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    storage = _UpgradeStorage({
      StartupPreferencesService.key: oldConsent,
      SharedPreferencesSessionStore.key: originalSession,
    });
    SharedPreferencesAsyncPlatform.instance = storage;
    FlutterSecureStorage.setMockInitialValues({});
    repository = SharedPreferencesStartupRepository(
      StartupPreferencesService(SharedPreferencesAsync()),
    );
  });

  Future<ProviderContainer> launch(WidgetTester tester) async {
    final preferences = SharedPreferencesAsync();
    await pumpTestAdmin9App(
      tester,
      startupRepository: repository,
      authenticationGateway: LocalAuthenticationGateway(
        preferences: preferences,
        sessionStore: SharedPreferencesSessionStore(preferences),
      ),
    );
    return ProviderScope.containerOf(tester.element(find.byType(Admin9App)));
  }

  for (final action in ['accept', 'decline', 'save failure']) {
    testWidgets('upgrade with a recoverable session: $action', (tester) async {
      final container = await launch(tester);
      expect(
        container.read(startupCoordinatorProvider).phase,
        StartupPhase.privacy,
      );
      expect(storage.sessionReads, 0);
      expect(storage.sessionClears, 0);
      expect(
        await SharedPreferencesAsync().getString(StartupPreferencesService.key),
        oldConsent,
      );

      storage.failConsentWrite = action == 'save failure';
      final beforeAcceptance = DateTime.now().toUtc();
      await tester.tap(
        find.byKey(
          ValueKey(action == 'decline' ? 'privacy-limited' : 'privacy-accept'),
        ),
      );
      await tester.pumpAndSettle();
      final startup = container.read(startupCoordinatorProvider);
      expect(startup.phase, StartupPhase.ready);
      expect(startup.persistenceWarning, action == 'save failure');
      if (action == 'accept') {
        expect(startup.accessMode, AccessMode.full);
        expect(
          container.read(authenticationProvider).session?.accountId,
          'old-account',
        );
        expect(storage.sessionReads, 1);
        expect(storage.sessionClears, 0);
        final consent = (await repository.load()).privacyConsent!;
        expect(consent.policyId, currentPrivacyPolicyId);
        expect(consent.policyVersion, currentPrivacyPolicyVersion);
        expect(consent.acceptedAt.isUtc, isTrue);
        expect(consent.acceptedAt.isBefore(beforeAcceptance), isFalse);
        expect(consent.acceptedAt.isAfter(DateTime.now().toUtc()), isFalse);

        // A new app and provider container read the same persistent records.
        await tester.pumpWidget(const SizedBox.shrink());
        final restarted = await launch(tester);
        expect(
          restarted.read(startupCoordinatorProvider).phase,
          StartupPhase.ready,
        );
        expect(
          restarted.read(startupCoordinatorProvider).accessMode,
          AccessMode.full,
        );
        expect(
          restarted.read(authenticationProvider).session?.accountId,
          'old-account',
        );
        expect(
          (await repository.load()).privacyConsent!.acceptedAt,
          consent.acceptedAt,
        );
        expect(storage.sessionReads, 2);
        expect(storage.sessionClears, 0);
      } else {
        expect(startup.accessMode, AccessMode.limited);
        expect(container.read(authenticationProvider).session, isNull);
        expect(storage.sessionReads, 0);
        expect(storage.sessionClears, 1);
        expect(
          await SharedPreferencesAsync().containsKey(
            SharedPreferencesSessionStore.key,
          ),
          isFalse,
        );
        expect(
          await SharedPreferencesAsync().getString(
            StartupPreferencesService.key,
          ),
          oldConsent,
        );
      }
    });
  }
}

final class _UpgradeStorage extends InMemorySharedPreferencesAsync {
  _UpgradeStorage(super.data) : super.withData();

  bool failConsentWrite = false;
  int sessionReads = 0;
  int sessionClears = 0;

  @override
  Future<String?> getString(String key, SharedPreferencesOptions options) {
    if (key == SharedPreferencesSessionStore.key) sessionReads++;
    return super.getString(key, options);
  }

  @override
  Future<bool> clear(
    ClearPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) {
    if (parameters.filter.allowList?.contains(
          SharedPreferencesSessionStore.key,
        ) ??
        true) {
      sessionClears++;
    }
    return super.clear(parameters, options);
  }

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) {
    if (failConsentWrite && key == StartupPreferencesService.key) {
      throw StateError('consent write failed');
    }
    return super.setString(key, value, options);
  }
}
