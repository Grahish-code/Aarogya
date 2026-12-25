import 'dart:math' as math;

import '../models/log_entry.dart';
import '../models/misc.dart';
import '../models/user_profile.dart';
import 'activity_calc.dart';
import 'nutrition_calc.dart';

/// One day's energy balance: what went in, what went out, and the estimated
/// change in body FAT. All of it is plain arithmetic, so the same inputs always
/// give the same answer, and every number comes with an honest margin.
///
///   burn  = resting energy x 1.2          (resting + ordinary daily movement,
///                                           including about 3000 steps)
///         + walking beyond 3000 steps
///         + logged exercise
///   net   = food eaten - burn
///   fat   = net / 7700 kcal per kg of body fat
///
/// The range is an 80% interval built from the uncertainty of each part
/// (database foods 10%, AI-estimated foods 15-40%, resting burn 8%, walking and
/// exercise 25%), combined as independent errors.
class EnergyReport {
  final double intake;
  final double base;
  final double stepsKcal;
  final double exerciseKcal;
  final double burn;
  final double net;
  final double sigma; // 1-sigma, in kcal
  final double fatKg; // best estimate (positive = gained)
  final double fatLow;
  final double fatHigh;
  final int estimatedItems;
  final int items;

  const EnergyReport({
    required this.intake,
    required this.base,
    required this.stepsKcal,
    required this.exerciseKcal,
    required this.burn,
    required this.net,
    required this.sigma,
    required this.fatKg,
    required this.fatLow,
    required this.fatHigh,
    required this.estimatedItems,
    required this.items,
  });

  static const EnergyReport empty = EnergyReport(
      intake: 0, base: 0, stepsKcal: 0, exerciseKcal: 0, burn: 0, net: 0, sigma: 0,
      fatKg: 0, fatLow: 0, fatHigh: 0, estimatedItems: 0, items: 0);

  bool get hasData => items > 0;

  /// "+0.04 to +0.12 kg" style text.
  String get rangeText => EnergyBalance.rangeOf(fatLow, fatHigh);

  /// "gained about 0.04 to 0.12 kg" / "lost about ..." / "stayed about the same".
  String headline({bool past = true}) =>
      EnergyBalance.headlineOf(fatLow, fatHigh, hasData: hasData, past: past);

  /// Short version for chips: "-0.12 kg".
  String get shortText => '${fatKg >= 0 ? '+' : '-'}${fatKg.abs().toStringAsFixed(2)} kg';
}

class EnergyBalance {
  static String rangeOf(double lo, double hi) {
    String f(double v) => '${v >= 0 ? '+' : '-'}${v.abs().toStringAsFixed(2)}';
    return '${f(lo)} to ${f(hi)} kg';
  }

  static String headlineOf(double lo, double hi, {required bool hasData, bool past = true}) {
    if (!hasData) return past ? 'Nothing was logged' : 'Nothing logged yet';
    String a(double v) => v.abs().toStringAsFixed(2);
    if (lo >= 0.01) {
      return '${past ? 'gained' : 'heading for a gain of'} about ${a(lo)} to ${a(hi)} kg';
    }
    if (hi <= -0.01) {
      return '${past ? 'lost' : 'heading for a loss of'} about ${a(hi)} to ${a(lo)} kg';
    }
    return past
        ? 'stayed about the same (${rangeOf(lo, hi)})'
        : 'heading for no real change (${rangeOf(lo, hi)})';
  }

  static const double kcalPerKg = 7700;
  static const double z80 = 1.2816; // 80% two-sided interval
  static const int baselineSteps = 3000; // already inside the 1.2 factor

  /// [foodUnc] is the uncertainty fraction of each food entry, in the same order
  /// as [logs]. Entries logged before this feature count as 15%.
  static EnergyReport compute({
    required UserProfile profile,
    required List<LogEntry> logs,
    required int steps,
    double distanceKm = 0,
    required List<ExerciseEntry> exercises,
    double burnCalibration = 1.0,
  }) {
    final base = NutritionCalc.bmr(profile) * 1.2 * burnCalibration;

    double walk(int s, double km) => ActivityCalc.stepsKcal(
        steps: s, distanceKm: km, weightKg: profile.weightKg, heightCm: profile.heightCm);
    final allWalk = steps <= 0 ? 0.0 : walk(steps, distanceKm);
    final baseWalk = walk(math.min(steps, baselineSteps), 0);
    final extraWalk = math.max(0.0, allWalk - baseWalk);

    final ex = exercises.fold<double>(0, (s, e) => s + e.kcal);
    final intake = logs.fold<double>(0, (s, l) => s + l.kcal);

    var v = 0.0;
    var estimated = 0;
    for (final l in logs) {
      final u = l.unc <= 0 ? 0.15 : l.unc;
      if (l.estimated) estimated++;
      v += math.pow(l.kcal * u, 2).toDouble();
    }
    v += math.pow(base * 0.08, 2).toDouble();
    v += math.pow(extraWalk * 0.25, 2).toDouble();
    v += math.pow(ex * 0.25, 2).toDouble();
    final sigma = math.sqrt(v);

    final burn = base + extraWalk + ex;
    final net = intake - burn;
    final mid = net / kcalPerKg;
    final half = z80 * sigma / kcalPerKg;
    return EnergyReport(
      intake: intake,
      base: base,
      stepsKcal: extraWalk,
      exerciseKcal: ex,
      burn: burn,
      net: net,
      sigma: sigma,
      fatKg: mid,
      fatLow: mid - half,
      fatHigh: mid + half,
      estimatedItems: estimated,
      items: logs.length,
    );
  }

  /// The planned daily fat change from the user's goal (negative = loss).
  static double goalDailyKg(UserProfile p) {
    final perDay = p.weeklyRateKg / 7;
    if (p.goal == 'lose') return -perDay;
    if (p.goal == 'gain') return perDay;
    return 0;
  }

  /// One short sentence comparing the day with the goal pace.
  static String paceLine(EnergyReport r, UserProfile p) {
    if (!r.hasData) return '';
    final goal = goalDailyKg(p);
    final diff = r.fatKg - goal;
    if (p.goal == 'lose') {
      if (diff <= 0.02) return 'On or ahead of your pace for losing ${p.weeklyRateKg.toStringAsFixed(2)} kg a week.';
      return 'Behind your pace by about ${(diff * kcalPerKg).round()} kcal.';
    }
    if (p.goal == 'gain') {
      if (diff >= -0.02) return 'On or ahead of your pace for gaining ${p.weeklyRateKg.toStringAsFixed(2)} kg a week.';
      return 'Behind your pace by about ${(-diff * kcalPerKg).round()} kcal.';
    }
    if (diff.abs() <= 0.03) return 'Right on your maintenance goal.';
    return diff > 0
        ? 'About ${(diff * kcalPerKg).round()} kcal above maintenance.'
        : 'About ${(-diff * kcalPerKg).round()} kcal below maintenance.';
  }

  /// How many kcal today is OFF the goal pace, using the full day's burn.
  /// Positive = more food than the plan allows (or less loss than planned).
  static double overPlanKcal(EnergyReport r, UserProfile p) {
    final planned = goalDailyKg(p) * kcalPerKg;
    return r.net - planned;
  }

  /// Nudges the resting-burn estimate using real weigh-ins, but only when there
  /// is enough data (two weeks, ten logged days). Capped at +-10%, damped by half.
  static double calibration({
    required List<WeightEntry> weights,
    required Map<String, double> netByDay, // dayKey -> net kcal, logged days only
    required DateTime today,
  }) {
    if (weights.length < 2 || netByDay.length < 10) return 1.0;
    final sorted = [...weights]..sort((a, b) => a.day.compareTo(b.day));
    final last = sorted.last;
    final from = last.day.subtract(const Duration(days: 28));
    final inRange = sorted.where((w) => !w.day.isBefore(from)).toList();
    if (inRange.length < 2) return 1.0;
    final first = inRange.first;
    final span = last.day.difference(first.day).inDays;
    if (span < 14) return 1.0;
    final days = netByDay.length;
    final sumNet = netByDay.values.fold<double>(0, (s, v) => s + v);
    final predictedKg = sumNet / kcalPerKg;
    final actualKg = last.kg - first.kg;
    // Daily kcal the model got wrong. Positive = person burns more than modelled.
    final errPerDay = (predictedKg - actualKg) * kcalPerKg / days;
    final baseApprox = 1800.0;
    final f = 1 + (errPerDay / baseApprox) * 0.5;
    return f.clamp(0.9, 1.1).toDouble();
  }
}
