import 'analytics_service.dart';
import 'settings_service.dart';

/// Detects the four one-time onboarding milestones (spec 018 FR-009: first launch, first
/// list created, first item added, 5th item added) and fires `AnalyticsService
/// .onboardingMilestone` with the elapsed time since the previous milestone. Each
/// milestone fires at most once, ever — persisted via [SettingsService] so re-launching
/// the app doesn't refire `firstLaunch`.
///
/// Kept as its own service (constitution Principle II) rather than folded into
/// `AnalyticsService`, which stays a thin stateless logging wrapper.
class OnboardingMilestoneTracker {
  OnboardingMilestoneTracker(this._settings, this._analytics);

  final SettingsService _settings;
  final AnalyticsService _analytics;

  Future<void> recordFirstLaunch() => _recordIfFirst(OnboardingMilestoneKey.firstLaunch, AnalyticsMilestone.firstLaunch);

  Future<void> recordListCreated() => _recordIfFirst(OnboardingMilestoneKey.firstList, AnalyticsMilestone.firstList);

  /// Call after every successful item add. Fires `firstItem` on the very first call, and
  /// `fifthItem` once the running total (persisted separately from the milestone
  /// timestamps) reaches 5 — both are independent first-occurrence checks, so both can
  /// fire from the same call only if items 1 and 5 are literally the same call, which
  /// can't happen since the counter increments by exactly one each time.
  Future<void> recordItemAdded() async {
    await _recordIfFirst(OnboardingMilestoneKey.firstItem, AnalyticsMilestone.firstItem);

    final int total = await _settings.getOnboardingTotalItemsAdded() + 1;
    await _settings.setOnboardingTotalItemsAdded(total);
    if (total == 5) {
      await _recordIfFirst(OnboardingMilestoneKey.fifthItem, AnalyticsMilestone.fifthItem);
    }
  }

  Future<void> _recordIfFirst(OnboardingMilestoneKey key, AnalyticsMilestone milestone) async {
    final DateTime? existing = await _settings.getOnboardingMilestoneAt(key);
    if (existing != null) return; // already fired — first-occurrence only

    final DateTime now = DateTime.now().toUtc();
    final int secondsSincePrevious = await _secondsSincePreviousMilestone(key, now);
    await _settings.setOnboardingMilestoneAt(key, now);
    await _analytics.onboardingMilestone(milestone, secondsSincePrevious);
  }

  /// The milestone immediately before [key] in the fixed onboarding order
  /// (firstLaunch → firstList → firstItem → fifthItem). `firstLaunch` has no
  /// predecessor, so its delta is always 0.
  Future<int> _secondsSincePreviousMilestone(OnboardingMilestoneKey key, DateTime now) async {
    final OnboardingMilestoneKey? previousKey = switch (key) {
      OnboardingMilestoneKey.firstLaunch => null,
      OnboardingMilestoneKey.firstList => OnboardingMilestoneKey.firstLaunch,
      OnboardingMilestoneKey.firstItem => OnboardingMilestoneKey.firstList,
      OnboardingMilestoneKey.fifthItem => OnboardingMilestoneKey.firstItem,
    };
    if (previousKey == null) return 0;

    final DateTime? previous = await _settings.getOnboardingMilestoneAt(previousKey);
    if (previous == null) return 0; // predecessor never fired (e.g. list existed pre-install) — no baseline
    return now.difference(previous).inSeconds;
  }
}
