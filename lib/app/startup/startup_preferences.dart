const currentPrivacyPolicyId = 'dev.admin9.starter/privacy-policy';
const currentPrivacyPolicyVersion = 2;

final class PrivacyConsentRecord {
  const PrivacyConsentRecord({
    required this.policyId,
    required this.policyVersion,
    required this.acceptedAt,
  });

  final String policyId;
  final int policyVersion;
  final DateTime acceptedAt;

  bool get isCurrent =>
      policyId == currentPrivacyPolicyId &&
      policyVersion == currentPrivacyPolicyVersion;

  Map<String, Object> toJson() => {
    'policyId': policyId,
    'policyVersion': policyVersion,
    'acceptedAt': acceptedAt.toUtc().toIso8601String(),
  };

  static PrivacyConsentRecord? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final policyVersion = value['policyVersion'];
    final policyId = value['policyId'];
    final rawTime = value['acceptedAt'];
    if (policyId is! String || policyVersion is! int || rawTime is! String) {
      return null;
    }
    final acceptedAt = DateTime.tryParse(rawTime);
    // The store writes canonical UTC. tryParse alone normalizes invalid dates.
    if (acceptedAt == null || acceptedAt.toUtc().toIso8601String() != rawTime) {
      return null;
    }
    return PrivacyConsentRecord(
      policyId: policyId,
      policyVersion: policyVersion,
      acceptedAt: acceptedAt,
    );
  }
}

final class StartupPreferences {
  const StartupPreferences({
    this.privacyConsent,
    this.onboardingVersion,
    this.exposures = const {},
  });

  final PrivacyConsentRecord? privacyConsent;
  final int? onboardingVersion;
  final Map<String, List<DateTime>> exposures;

  StartupPreferences copyWith({
    PrivacyConsentRecord? privacyConsent,
    bool clearPrivacyConsent = false,
    int? onboardingVersion,
    Map<String, List<DateTime>>? exposures,
  }) => StartupPreferences(
    privacyConsent: clearPrivacyConsent
        ? null
        : privacyConsent ?? this.privacyConsent,
    onboardingVersion: onboardingVersion ?? this.onboardingVersion,
    exposures: exposures ?? this.exposures,
  );
}
