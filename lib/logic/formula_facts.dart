import 'dart:math' as math;

import '../config/app_config.dart';
import '../models/user_profile.dart';
import 'nutrition_calc.dart';
import 'plan_params.dart';

/// Plain-text description of exactly how the app turned a profile into numbers.
/// The explanation sheet and the chat advisor both read this, so they always
/// agree with the real code.
class FormulaFacts {
  static String _n(double v, [int d = 0]) => v.toStringAsFixed(d);

  static String build(UserProfile p, Targets t, PlanParams plan, int stepTarget) {
    final b = StringBuffer();
    final factor = NutritionCalc.activityFactors[p.activity] ?? 1.375;
    b.writeln('GOAL-BASED FORMULA: how the app set this person\'s numbers');
    b.writeln(
        '1. Resting energy (BMR, Mifflin-St Jeor) = 10 x weight ${_n(p.weightKg, 1)} kg + 6.25 x height ${_n(p.heightCm)} cm - 5 x age ${p.age} ${p.isMale ? '+ 5' : '- 161'} = ${t.bmr.round()} kcal a day.');
    b.writeln(
        '2. Maintenance (TDEE) = BMR x activity factor ${_n(factor, 3)} (${p.activity}) = ${t.tdee.round()} kcal a day. That is what keeps weight steady.');
    if (p.goal == 'lose') {
      final rate = math.min(p.weeklyRateKg, AppConfig.maxWeeklyLossKg);
      b.writeln(
          '3. Goal: LOSE. Planned pace ${_n(rate, 2)} kg a week. 1 kg of body fat is about 7700 kcal, so the daily deficit = ${_n(rate, 2)} x 7700 / 7 = ${_n(rate * 1100)} kcal. '
          'It is capped at ${(AppConfig.maxDeficitFraction * 100).round()}% of maintenance and the pace at ${AppConfig.maxWeeklyLossKg} kg a week for safety.');
    } else if (p.goal == 'gain') {
      b.writeln(
          '3. Goal: GAIN. Planned pace ${_n(p.weeklyRateKg, 2)} kg a week. A daily surplus of about ${_n(math.min(p.weeklyRateKg * 1100, 500.0))} kcal (capped at 500) is added to maintenance.');
    } else {
      b.writeln('3. Goal: MAINTAIN. The target equals maintenance.');
    }
    final floor = p.isMale ? AppConfig.minKcalMale : AppConfig.minKcalFemale;
    b.writeln(
        '4. Daily calorie target = ${t.calories.round()} kcal (rounded to 10). Safety floor: never below $floor kcal.${t.note.isEmpty ? '' : ' Note: ${t.note}'}');
    final ref = p.goal == 'lose' ? (p.weightKg + p.targetWeightKg) / 2 : p.weightKg;
    final perKg = p.goal == 'gain' ? 1.8 : (p.goal == 'lose' ? 1.6 : 1.4);
    b.writeln(
        '5. Protein target = ${t.protein.round()} g: about ${_n(perKg, 1)} g per kg of reference weight ${_n(ref, 1)} kg (${p.goal == 'lose' ? 'average of current and target weight, to protect muscle while losing' : 'current weight'}), kept between 50 and 180 g.');
    b.writeln(
        '6. Fat is 25% of calories = ${t.fat.round()} g. Carbs fill the rest = ${t.carbs.round()} g.');
    final w = NutritionCalc.weeksToGoal(p);
    if (w != null) {
      b.writeln(
          '7. Time to target ${_n(p.targetWeightKg, 1)} kg: about ${w.ceil()} weeks at this pace (${_n((p.weightKg - p.targetWeightKg).abs(), 1)} kg to go).');
    }
    b.writeln(
        '8. Step goal $stepTarget steps a day (set in Settings). Walking and exercise are counted as calories burned.');
    b.writeln(
        '9. Food-quality limits for the Calories card, set from the pace (${plan.source == 'ai' ? 'tuned by AI' : 'plain formula'}): bad calories at most ${(plan.maxBadShare * 100).round()}%, good calories at least ${(plan.minGoodShare * 100).round()}%, protein at least ${(plan.minProteinFraction * 100).round()}% of target, eating up to ${(plan.calTolerance * 100).round()}% over target is tolerated, eating below ${(plan.minEatFraction * 100).round()}% of target counts as under-eating. ${plan.rationale}');
    b.writeln(
        '10. Daily weight log: burn = BMR x 1.2 (includes about 3000 steps of normal movement) + walking beyond 3000 steps + logged exercise. Net = food - burn. Fat change = net / 7700 kcal per kg. The shown range is an 80% estimate from known uncertainty (database foods about 10%, AI-estimated foods 15 to 40%, resting burn 8%, walking and exercise 25%).');
    return b.toString();
  }

  /// A readable explanation built by code, used when no AI answers.
  static String fallback(UserProfile p, Targets t, PlanParams plan, int stepTarget) {
    final raw = build(p, t, plan, stepTarget).split('\n');
    final b = StringBuffer('### How your numbers were set\n');
    for (final l in raw.skip(1)) {
      if (l.trim().isEmpty) continue;
      b.writeln('- ${l.replaceFirst(RegExp(r'^\d+\.\s*'), '')}');
    }
    return b.toString();
  }
}
