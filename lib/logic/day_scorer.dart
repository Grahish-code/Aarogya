import 'dart:math' as math;

import '../models/log_entry.dart';
import 'plan_params.dart';

/// Totals for a list of food entries.
class DayTotals {
  final double kcal;
  final double good;
  final double ok;
  final double bad;
  final double protein;
  final double carbs;
  final double fat;
  final double satFat;
  final double sugar;
  final double fiber;
  final double sodium;
  final double cholesterol;
  final double iron;
  final double zinc;
  final int count;

  const DayTotals({
    this.kcal = 0,
    this.good = 0,
    this.ok = 0,
    this.bad = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.satFat = 0,
    this.sugar = 0,
    this.fiber = 0,
    this.sodium = 0,
    this.cholesterol = 0,
    this.iron = 0,
    this.zinc = 0,
    this.count = 0,
  });

  double get goodShare => kcal <= 0 ? 0 : good / kcal;
  double get badShare => kcal <= 0 ? 0 : bad / kcal;
  double get okShare => kcal <= 0 ? 0 : ok / kcal;

  factory DayTotals.from(List<LogEntry> logs) {
    double kcal = 0, good = 0, ok = 0, bad = 0, protein = 0, carbs = 0, fat = 0;
    double satFat = 0, sugar = 0, fiber = 0, sodium = 0, cholesterol = 0, iron = 0, zinc = 0;
    for (final l in logs) {
      kcal += l.kcal;
      protein += l.protein;
      carbs += l.carbs;
      fat += l.fat;
      satFat += l.satFat;
      sugar += l.sugar;
      fiber += l.fiber;
      sodium += l.sodium;
      cholesterol += l.cholesterol;
      iron += l.iron;
      zinc += l.zinc;
      if (l.parts.isNotEmpty) {
        for (final pt in l.parts) {
          if (pt.quality == 'good') {
            good += pt.kcal;
          } else if (pt.quality == 'bad') {
            bad += pt.kcal;
          } else {
            ok += pt.kcal;
          }
        }
      } else if (l.quality == 'good') {
        good += l.kcal;
      } else if (l.quality == 'bad') {
        bad += l.kcal;
      } else {
        ok += l.kcal;
      }
    }
    return DayTotals(
        kcal: kcal,
        good: good,
        ok: ok,
        bad: bad,
        protein: protein,
        carbs: carbs,
        fat: fat,
        satFat: satFat,
        sugar: sugar,
        fiber: fiber,
        sodium: sodium,
        cholesterol: cholesterol,
        iron: iron,
        zinc: zinc,
        count: logs.length);
  }
}

class DayInput {
  final DayTotals totals;
  final int steps;
  final int promiseBreaks;
  const DayInput({required this.totals, required this.steps, required this.promiseBreaks});
}

class DayScore {
  final int total;
  final int calPts;
  final int badPts;
  final int goodPts;
  final int proteinPts;
  final int stepsPts;
  final int promisePts;
  final String verdict; // healthy | unfit | unlogged
  final List<String> reasons;

  const DayScore({
    required this.total,
    required this.calPts,
    required this.badPts,
    required this.goodPts,
    required this.proteinPts,
    required this.stepsPts,
    required this.promisePts,
    required this.verdict,
    required this.reasons,
  });
}

/// The fixed formula. Score out of 100:
///
///   calories vs target ............ 35
///   bad-calorie share ............. 15
///   good-calorie share ............ 10
///   protein ....................... 10
///   steps ......................... 20
///   no promise broken ............. 10
///
/// healthy = score >= plan.healthyThreshold, unless a hard limit trips:
/// more than 140% of target, less than 50% of target, or bad calories more
/// than 25 points above the allowed share.
/// A day with nothing logged is "unlogged", not "unfit".
class DayScorer {
  static const double wCal = 35, wBad = 15, wGood = 10, wProtein = 10, wSteps = 20, wPromise = 10;

  static String _pct(double v) => '${(v * 100).round()}%';

  static DayScore score(
    DayInput d,
    PlanParams p, {
    required double calTarget,
    required double proteinTarget,
  }) {
    final t = d.totals;
    if (t.count == 0 || t.kcal <= 0) {
      return const DayScore(
        total: 0,
        calPts: 0,
        badPts: 0,
        goodPts: 0,
        proteinPts: 0,
        stepsPts: 0,
        promisePts: 0,
        verdict: 'unlogged',
        reasons: ['Nothing was logged'],
      );
    }

    final reasons = <String>[];
    final ratio = calTarget <= 0 ? 1.0 : t.kcal / calTarget;

    // 1. Calories (35)
    double cal;
    if (ratio < p.minEatFraction) {
      cal = wCal * (ratio / p.minEatFraction);
      reasons.add('Ate only ${_pct(ratio)} of your ${calTarget.round()} kcal target');
    } else if (ratio <= 1 + p.calTolerance) {
      cal = wCal;
    } else {
      cal = wCal * math.max(0.0, 1 - (ratio - (1 + p.calTolerance)) / 0.25);
      reasons.add('Calories ${_pct(ratio - 1)} over target');
    }

    // 2. Bad calories (15)
    double bad = wBad;
    if (t.badShare > p.maxBadShare) {
      bad = wBad * math.max(0.0, 1 - (t.badShare - p.maxBadShare) / 0.30);
      reasons.add('Bad calories ${_pct(t.badShare)} (limit ${_pct(p.maxBadShare)})');
    }

    // 3. Good calories (10)
    final goodFrac = math.min(1.0, t.goodShare / p.minGoodShare);
    final good = wGood * goodFrac;
    if (goodFrac < 1.0) {
      reasons.add('Good calories only ${_pct(t.goodShare)} (aim ${_pct(p.minGoodShare)})');
    }

    // 4. Protein (10)
    final protNeed = proteinTarget * p.minProteinFraction;
    final protFrac = protNeed <= 0 ? 1.0 : math.min(1.0, t.protein / protNeed);
    final protein = wProtein * protFrac;
    if (protFrac < 1.0) {
      reasons.add('Protein ${t.protein.round()} of ${proteinTarget.round()} g');
    }

    // 5. Steps (20)
    final stepNeed = p.stepGoal * p.minStepFraction;
    final stepFrac = stepNeed <= 0 ? 1.0 : math.min(1.0, d.steps / stepNeed);
    final steps = wSteps * stepFrac;
    if (stepFrac < 1.0) {
      reasons.add('Steps ${d.steps} of ${p.stepGoal}');
    }

    // 6. Promises (10)
    final promise = d.promiseBreaks == 0 ? wPromise : 0.0;
    if (d.promiseBreaks > 0) {
      reasons.add(d.promiseBreaks == 1 ? 'Broke a promise' : 'Broke ${d.promiseBreaks} promises');
    }

    final total = (cal + bad + good + protein + steps + promise).round().clamp(0, 100).toInt();

    var verdict = total >= p.healthyThreshold ? 'healthy' : 'unfit';
    if (ratio > 1.40) {
      verdict = 'unfit';
      reasons.insert(0, 'Hard limit: more than 140% of target');
    } else if (ratio < 0.50) {
      verdict = 'unfit';
      reasons.insert(0, 'Hard limit: less than half of target (not safe or sustainable)');
    } else if (t.badShare > p.maxBadShare + 0.25) {
      verdict = 'unfit';
      reasons.insert(0, 'Hard limit: bad calories above ${_pct(p.maxBadShare + 0.25)} of the day');
    }
    if (reasons.isEmpty) reasons.add('Everything on plan');

    return DayScore(
      total: total,
      calPts: cal.round(),
      badPts: bad.round(),
      goodPts: good.round(),
      proteinPts: protein.round(),
      stepsPts: steps.round(),
      promisePts: promise.round(),
      verdict: verdict,
      reasons: reasons,
    );
  }
}
