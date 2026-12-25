import 'dart:math' as math;

import '../config/app_config.dart';
import '../models/user_profile.dart';

class Targets {
  final double bmr;
  final double tdee;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double sugarMax;

  /// Positive = daily deficit, negative = daily surplus.
  final double dailyDeficit;

  /// True when the plan was raised to the safety floor.
  final bool clamped;
  final String note;

  const Targets({
    required this.bmr,
    required this.tdee,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.sugarMax = 30,
    required this.dailyDeficit,
    required this.clamped,
    required this.note,
  });
}

/// All the maths lives here. No AI, no guessing.
class NutritionCalc {
  static const Map<String, double> activityFactors = {
    'sedentary': 1.2,
    'light': 1.375,
    'moderate': 1.55,
    'active': 1.725,
  };

  /// Mifflin-St Jeor.
  static double bmr(UserProfile p) =>
      10 * p.weightKg + 6.25 * p.heightCm - 5 * p.age + (p.isMale ? 5 : -161);

  static double tdee(UserProfile p) =>
      p.estimatedMaintenanceKcal ?? (bmr(p) * (activityFactors[p.activity] ?? 1.375));

  static Targets targets(UserProfile p) {
    final b = bmr(p);
    final t = tdee(p);
    var cal = t;
    var note = '';
    var clamped = false;

    if (p.goal == 'lose') {
      final rate = math.min(p.weeklyRateKg, AppConfig.maxWeeklyLossKg);
      var deficit = rate * 1100; // ~7700 kcal per kg, spread over 7 days
      final maxDeficit = t * AppConfig.maxDeficitFraction;
      if (deficit > maxDeficit) {
        deficit = maxDeficit;
        note = 'Pace limited to a safe deficit (max ${(AppConfig.maxDeficitFraction * 100).round()}% below maintenance).';
      }
      cal = t - deficit;
    } else if (p.goal == 'gain') {
      cal = t + math.min(p.weeklyRateKg * 1100, 500.0);
    }

    final floor = (p.isMale ? AppConfig.minKcalMale : AppConfig.minKcalFemale).toDouble();
    if (cal < floor) {
      cal = floor;
      clamped = true;
      note = 'Raised to the safe minimum of ${floor.round()} kcal/day. Eating less than this is not safe without a doctor.';
    }
    cal = (cal / 10).round() * 10.0;

    final ref = p.goal == 'lose' ? (p.weightKg + p.targetWeightKg) / 2 : p.weightKg;
    final perKg = p.goal == 'gain' ? 1.8 : (p.goal == 'lose' ? 1.6 : 1.4);
    final protein = math.max(50.0, math.min(180.0, (ref * perKg / 5).round() * 5.0));
    final fat = (cal * 0.25 / 9).roundToDouble();
    final carbs = math.max(50.0, ((cal - protein * 4 - fat * 9) / 4).roundToDouble());
    final sugarMax = p.sugarMaxG ?? math.max(15.0, math.min(45.0, (cal * 0.05 / 4).roundToDouble()));

    return Targets(
      bmr: b,
      tdee: t,
      calories: cal,
      protein: protein,
      carbs: carbs,
      fat: fat,
      sugarMax: sugarMax,
      dailyDeficit: t - cal,
      clamped: clamped,
      note: note,
    );
  }

  /// Rough weeks to reach the target weight at the planned pace.
  static double? weeksToGoal(UserProfile p) {
    if (p.goal == 'maintain' || p.weeklyRateKg <= 0) return null;
    final diff = (p.weightKg - p.targetWeightKg).abs();
    final rate = p.goal == 'lose' ? math.min(p.weeklyRateKg, AppConfig.maxWeeklyLossKg) : p.weeklyRateKg;
    return diff / rate;
  }

  /// Returns a warning when goal and target weight contradict each other.
  static String? goalWarning(UserProfile p) {
    if (p.goal == 'lose' && p.targetWeightKg >= p.weightKg) {
      return 'Your goal is to lose weight but the target is not below your current weight.';
    }
    if (p.goal == 'gain' && p.targetWeightKg <= p.weightKg) {
      return 'Your goal is to gain weight but the target is not above your current weight.';
    }
    return null;
  }

  /// kcal = MET x weight(kg) x hours
  static double exerciseKcal(double met, double weightKg, double minutes) =>
      met * weightKg * minutes / 60;

  static const List<List<Object>> _mets = [
    [9.8, 'run', 'jog'],
    [7.5, 'cycl', 'bike'],
    [6.0, 'swim'],
    [2.5, 'yoga'],
    [8.0, 'hiit', 'crossfit'],
    [11.0, 'skipping', 'rope'],
    [8.0, 'stair'],
    [6.0, 'hike', 'trek'],
    [7.0, 'football', 'soccer'],
    [5.5, 'badminton'],
    [4.8, 'cricket'],
    [5.0, 'dance', 'zumba'],
    [5.0, 'gym', 'weight', 'workout', 'strength', 'lift', 'train', 'worked out'],
    [3.8, 'walk'],
  ];

  static double metFor(String activity) {
    final a = activity.toLowerCase();
    for (final row in _mets) {
      final met = row.first as double;
      for (var i = 1; i < row.length; i++) {
        if (a.contains(row[i] as String)) return met;
      }
    }
    return 4.0;
  }
}
