import '../core/dates.dart';
import '../logic/energy_balance.dart';

/// The result stored for one finished day.
class DayVerdict {
  final DateTime day;
  final int score; // 0-100
  final String verdict; // healthy | unfit | unlogged
  final double kcal;
  final double target;
  final double goodKcal;
  final double badKcal;
  final double protein;
  final int steps;
  final double burned; // kcal burned from steps
  final List<String> reasons;
  final DateTime decidedAt;

  // Energy report (new): estimated body-fat change for the day.
  final double burnTotal; // kcal burned in the day (resting + walking + exercise)
  final double exerciseKcal;
  final double fatKg; // best estimate, positive = gained
  final double fatLow;
  final double fatHigh;
  final int estimatedItems;
  final double sigma; // kcal

  const DayVerdict({
    required this.day,
    required this.score,
    required this.verdict,
    required this.kcal,
    required this.target,
    required this.goodKcal,
    required this.badKcal,
    required this.protein,
    required this.steps,
    required this.burned,
    required this.reasons,
    required this.decidedAt,
    this.burnTotal = 0,
    this.exerciseKcal = 0,
    this.fatKg = 0,
    this.fatLow = 0,
    this.fatHigh = 0,
    this.estimatedItems = 0,
    this.sigma = 0,
  });

  bool get hasReport => verdict != 'unlogged' && burnTotal > 0;
  double get netKcal => kcal - burnTotal;
  String get headline => EnergyBalance.headlineOf(fatLow, fatHigh, hasData: hasReport);
  String get rangeText => EnergyBalance.rangeOf(fatLow, fatHigh);

  bool get healthy => verdict == 'healthy';
  bool get unfit => verdict == 'unfit';

  Map<String, dynamic> toJson() => {
        'day': dayKey(day),
        'score': score,
        'verdict': verdict,
        'kcal': kcal,
        'target': target,
        'goodKcal': goodKcal,
        'badKcal': badKcal,
        'protein': protein,
        'steps': steps,
        'burned': burned,
        'reasons': reasons,
        'decidedAt': decidedAt.toIso8601String(),
        'burnTotal': burnTotal,
        'exerciseKcal': exerciseKcal,
        'fatKg': fatKg,
        'fatLow': fatLow,
        'fatHigh': fatHigh,
        'estimatedItems': estimatedItems,
        'sigma': sigma,
      };

  factory DayVerdict.fromJson(Map<String, dynamic> j) => DayVerdict(
        day: parseDayKey(j['day'] as String),
        score: (j['score'] as num).toInt(),
        verdict: j['verdict'] as String,
        kcal: (j['kcal'] as num).toDouble(),
        target: (j['target'] as num).toDouble(),
        goodKcal: ((j['goodKcal'] ?? 0) as num).toDouble(),
        badKcal: ((j['badKcal'] ?? 0) as num).toDouble(),
        protein: ((j['protein'] ?? 0) as num).toDouble(),
        steps: ((j['steps'] ?? 0) as num).toInt(),
        burned: ((j['burned'] ?? 0) as num).toDouble(),
        reasons: ((j['reasons'] ?? const []) as List).map((e) => e.toString()).toList(),
        decidedAt: DateTime.parse(j['decidedAt'] as String),
        burnTotal: ((j['burnTotal'] ?? 0) as num).toDouble(),
        exerciseKcal: ((j['exerciseKcal'] ?? 0) as num).toDouble(),
        fatKg: ((j['fatKg'] ?? 0) as num).toDouble(),
        fatLow: ((j['fatLow'] ?? 0) as num).toDouble(),
        fatHigh: ((j['fatHigh'] ?? 0) as num).toDouble(),
        estimatedItems: ((j['estimatedItems'] ?? 0) as num).toInt(),
        sigma: ((j['sigma'] ?? 0) as num).toDouble(),
      );
}
