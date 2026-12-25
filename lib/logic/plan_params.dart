import 'dart:convert';
import 'dart:math' as math;

import '../config/app_config.dart';
import '../models/user_profile.dart';

/// The "formula" that decides whether a day is healthy or unfit.
///
/// The SHAPE of the formula is fixed in day_scorer.dart. These numbers are the
/// knobs. They are first computed from your goal by [PlanBuilder.defaults] and
/// can then be tuned by the AI ([PlanBuilder.fromAiJson]). Every AI value is
/// clamped to safe limits, so a bad AI answer can never make the plan unsafe.
/// Calorie and protein targets are NOT here: they always come from
/// NutritionCalc, which has the safety floors.
class PlanParams {
  final int stepGoal;

  /// Eating up to this fraction above target is still fine (0.05 = 5%).
  final double calTolerance;

  /// Eating below this fraction of target counts as under-eating.
  final double minEatFraction;

  /// Max share of calories that may be "bad" calories.
  final double maxBadShare;

  /// Share of calories that should be "good" calories.
  final double minGoodShare;

  /// Fraction of the protein target that earns full protein points.
  final double minProteinFraction;

  /// Fraction of the step goal that earns full step points.
  final double minStepFraction;

  /// Day score (0-100) needed to be called healthy.
  final int healthyThreshold;

  final String source; // formula | ai
  final String rationale;

  const PlanParams({
    required this.stepGoal,
    required this.calTolerance,
    required this.minEatFraction,
    required this.maxBadShare,
    required this.minGoodShare,
    required this.minProteinFraction,
    required this.minStepFraction,
    required this.healthyThreshold,
    this.source = 'formula',
    this.rationale = '',
  });

  PlanParams copyWith({int? stepGoal, String? source, String? rationale}) => PlanParams(
        stepGoal: stepGoal ?? this.stepGoal,
        calTolerance: calTolerance,
        minEatFraction: minEatFraction,
        maxBadShare: maxBadShare,
        minGoodShare: minGoodShare,
        minProteinFraction: minProteinFraction,
        minStepFraction: minStepFraction,
        healthyThreshold: healthyThreshold,
        source: source ?? this.source,
        rationale: rationale ?? this.rationale,
      );

  Map<String, dynamic> toJson() => {
        'stepGoal': stepGoal,
        'calTolerance': calTolerance,
        'minEatFraction': minEatFraction,
        'maxBadShare': maxBadShare,
        'minGoodShare': minGoodShare,
        'minProteinFraction': minProteinFraction,
        'minStepFraction': minStepFraction,
        'healthyThreshold': healthyThreshold,
        'source': source,
        'rationale': rationale,
      };

  factory PlanParams.fromJson(Map<String, dynamic> j) => PlanBuilder.clamp(PlanParams(
        stepGoal: ((j['stepGoal'] ?? AppConfig.defaultStepTarget) as num).toInt(),
        calTolerance: ((j['calTolerance'] ?? 0.05) as num).toDouble(),
        minEatFraction: ((j['minEatFraction'] ?? 0.7) as num).toDouble(),
        maxBadShare: ((j['maxBadShare'] ?? 0.25) as num).toDouble(),
        minGoodShare: ((j['minGoodShare'] ?? 0.35) as num).toDouble(),
        minProteinFraction: ((j['minProteinFraction'] ?? 0.85) as num).toDouble(),
        minStepFraction: ((j['minStepFraction'] ?? 0.8) as num).toDouble(),
        healthyThreshold: ((j['healthyThreshold'] ?? 70) as num).toInt(),
        source: (j['source'] ?? 'formula') as String,
        rationale: (j['rationale'] ?? '') as String,
      ));
}

class PlanBuilder {
  /// Used before a profile exists.
  static const PlanParams neutral = PlanParams(
    stepGoal: AppConfig.defaultStepTarget,
    calTolerance: 0.08,
    minEatFraction: 0.70,
    maxBadShare: 0.30,
    minGoodShare: 0.30,
    minProteinFraction: 0.80,
    minStepFraction: 0.75,
    healthyThreshold: 65,
  );

  /// Goal-based starting formula. Stricter when you want to lose weight faster.
  static PlanParams defaults(UserProfile p, {int stepGoal = AppConfig.defaultStepTarget}) {
    // 0 = relaxed, 1 = the fastest pace the app allows.
    final a = (p.weeklyRateKg / AppConfig.maxWeeklyLossKg).clamp(0.0, 1.0).toDouble();
    if (p.goal == 'lose') {
      return clamp(PlanParams(
        stepGoal: stepGoal,
        calTolerance: 0.08 - 0.04 * a,
        minEatFraction: 0.70,
        maxBadShare: 0.30 - 0.12 * a,
        minGoodShare: 0.30 + 0.15 * a,
        minProteinFraction: 0.85,
        minStepFraction: 0.70 + 0.20 * a,
        healthyThreshold: (65 + 10 * a).round(),
        rationale:
            'Built from your fat-loss pace: the faster the pace, the less room for bad calories and skipped steps.',
      ));
    }
    if (p.goal == 'gain') {
      return clamp(PlanParams(
        stepGoal: stepGoal,
        calTolerance: 0.15,
        minEatFraction: 0.90,
        maxBadShare: 0.30,
        minGoodShare: 0.35,
        minProteinFraction: 0.95,
        minStepFraction: 0.60,
        healthyThreshold: 68,
        rationale:
            'Built for gaining: eating enough and enough protein matters most, over-eating a little is fine.',
      ));
    }
    return clamp(PlanParams(
      stepGoal: stepGoal,
      calTolerance: 0.10,
      minEatFraction: 0.75,
      maxBadShare: 0.30,
      minGoodShare: 0.30,
      minProteinFraction: 0.80,
      minStepFraction: 0.75,
      healthyThreshold: 65,
      rationale: 'Built for maintaining weight: balanced and flexible.',
    ));
  }

  static double _c(double v, double lo, double hi) => math.min(hi, math.max(lo, v));

  /// Forces every value into a safe range.
  static PlanParams clamp(PlanParams x) => PlanParams(
        stepGoal: x.stepGoal.clamp(3000, 20000).toInt(),
        calTolerance: _c(x.calTolerance, 0.02, 0.20),
        minEatFraction: _c(x.minEatFraction, 0.55, 0.95),
        maxBadShare: _c(x.maxBadShare, 0.10, 0.45),
        minGoodShare: _c(x.minGoodShare, 0.20, 0.65),
        minProteinFraction: _c(x.minProteinFraction, 0.50, 1.00),
        minStepFraction: _c(x.minStepFraction, 0.50, 1.00),
        healthyThreshold: x.healthyThreshold.clamp(55, 85).toInt(),
        source: x.source,
        rationale: x.rationale.length > 400 ? x.rationale.substring(0, 400) : x.rationale,
      );

  static double _num(Object? v, double fallback) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString().replaceAll('%', '').trim() ?? '') ?? fallback;
  }

  /// The AI may answer 0.25 or 25 for 25%.
  static double _frac(Object? v, double fallback) {
    final n = _num(v, fallback);
    return n > 1.5 ? n / 100 : n;
  }

  /// Build the plan from the AI's JSON, falling back to [base] per field.
  static PlanParams fromAiJson(Map<String, dynamic> j, PlanParams base) => clamp(PlanParams(
        stepGoal: _num(j['stepGoal'], base.stepGoal.toDouble()).round(),
        calTolerance: _frac(j['calTolerance'], base.calTolerance),
        minEatFraction: _frac(j['minEatFraction'], base.minEatFraction),
        maxBadShare: _frac(j['maxBadShare'], base.maxBadShare),
        minGoodShare: _frac(j['minGoodShare'], base.minGoodShare),
        minProteinFraction: _frac(j['minProteinFraction'], base.minProteinFraction),
        minStepFraction: _frac(j['minStepFraction'], base.minStepFraction),
        healthyThreshold: _num(j['healthyThreshold'], base.healthyThreshold.toDouble()).round(),
        source: 'ai',
        rationale: (j['rationale'] ?? base.rationale).toString().trim(),
      ));

  /// Pulls the first {...} block out of an AI reply and decodes it.
  static Map<String, dynamic>? extractJson(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final v = jsonDecode(text.substring(start, end + 1));
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }
}
