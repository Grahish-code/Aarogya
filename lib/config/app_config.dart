/// Fixed rules and defaults. Change these to tune the app.
class AppConfig {
  /// Used to schedule reminders at the right local time.
  static const String timezoneName = 'Asia/Kolkata';

  static const int defaultStepTarget = 8000;

  /// Food logged at or after this hour (24h) counts as "late night".
  static const int defaultLateNightHour = 22;

  /// SAFETY: the daily calorie target is never set below these floors,
  /// whatever pace you ask for.
  static const int minKcalMale = 1500;
  static const int minKcalFemale = 1200;

  /// SAFETY: the deficit is capped at this fraction of maintenance calories.
  static const double maxDeficitFraction = 0.25;

  /// SAFETY: fastest weekly weight loss the app will plan for.
  static const double maxWeeklyLossKg = 0.75;

  /// Fraction of manually logged exercise calories added back to the budget.
  static const double exerciseCredit = 1.0;

  static const int aiTimeoutSeconds = 25;
}
