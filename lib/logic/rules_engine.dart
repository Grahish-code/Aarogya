import '../core/dates.dart';
import '../models/log_entry.dart';
import '../models/promise.dart';
import 'condition_trackers.dart';

enum Severity { info, warn, high }

class Alert {
  final String id;
  final Severity severity;
  final String title;
  final String body; // plain-English message used when no AI is available
  final String? promiseId;

  const Alert({
    required this.id,
    required this.severity,
    required this.title,
    required this.body,
    this.promiseId,
  });
}

class DaySummary {
  final DateTime day;
  final double kcal;
  final double protein;
  final int steps;
  final int logCount;
  final int lateCount;

  const DaySummary({
    required this.day,
    required this.kcal,
    required this.protein,
    required this.steps,
    required this.logCount,
    required this.lateCount,
  });
}

class DayContext {
  final DateTime now;
  final double kcalEaten;
  final double kcalTarget;
  final double exerciseKcal;
  final double exerciseCredit; // fraction of exercise kcal added to the budget
  final double protein;
  final double proteinTarget;
  final int steps;
  final bool stepsKnown;
  final int stepTarget;
  final List<LogEntry> todayLogs;
  final List<DaySummary> history; // previous days, most recent first
  final List<Promise> promises;
  final int lateHour;
  final List<ConditionMeter> conditionMeters;

  const DayContext({
    required this.now,
    required this.kcalEaten,
    required this.kcalTarget,
    this.exerciseKcal = 0,
    this.exerciseCredit = 0.5,
    required this.protein,
    required this.proteinTarget,
    required this.steps,
    required this.stepsKnown,
    required this.stepTarget,
    required this.todayLogs,
    required this.history,
    required this.promises,
    required this.lateHour,
    this.conditionMeters = const [],
  });

  double get budget => kcalTarget + exerciseCredit * exerciseKcal;
  double get remaining => budget - kcalEaten;
}

bool isLateNight(DateTime t, int lateHour) => t.hour >= lateHour || t.hour < 4;

/// Plain if-then rules. This is the "minister" that watches you; the AI only
/// words the advice, it never decides what is wrong.
class RulesEngine {
  static List<Alert> evaluate(DayContext c) {
    final out = <Alert>[];
    final hour = c.now.hour;
    final remaining = c.remaining;

    // 1. Calorie budget
    if (c.budget > 0) {
      if (remaining < 0) {
        out.add(Alert(
          id: 'over_budget',
          severity: Severity.high,
          title: 'Over budget by ${(-remaining).round()} kcal',
          body:
              'No punishment and no skipped meals. Keep the rest of today light and protein-first, and do not add a "cheat" on top.',
        ));
      } else if (remaining <= c.budget * 0.12 && hour < 20 && c.kcalEaten > 0) {
        out.add(Alert(
          id: 'near_budget',
          severity: Severity.warn,
          title: 'Only ${remaining.round()} kcal left today',
          body: 'Spend them on protein and vegetables, not on a snack you will regret.',
        ));
      }
    }

    // 2. Late-night eating
    final lateToday = c.todayLogs.where((l) => isLateNight(l.time, c.lateHour)).toList();
    if (lateToday.isNotEmpty) {
      out.add(Alert(
        id: 'late_night',
        severity: Severity.warn,
        title: 'Late-night eating logged',
        body:
            'Food after ${c.lateHour}:00 is usually habit or boredom, not hunger. Tomorrow: water, a short walk, then decide.',
      ));
    }
    final recent = c.history.take(5).toList();
    final lateDays = recent.where((d) => d.lateCount > 0).length + (lateToday.isNotEmpty ? 1 : 0);
    if (lateDays >= 3) {
      out.add(Alert(
        id: 'late_pattern',
        severity: Severity.high,
        title: 'Late-night pattern: $lateDays of the last ${recent.length + 1} days',
        body:
            'This is no accident, it is a pattern. Decide your evening plan before dinner: what you eat, when the kitchen closes, and what you do instead.',
      ));
    }

    // 3. Protein
    if (hour >= 18 && c.todayLogs.isNotEmpty && c.proteinTarget > 0 && c.protein < c.proteinTarget * 0.5) {
      out.add(Alert(
        id: 'low_protein',
        severity: Severity.warn,
        title: 'Protein is behind: ${c.protein.round()}/${c.proteinTarget.round()} g',
        body: 'Make dinner protein-first: dal, paneer, eggs, chicken, curd or soya.',
      ));
    }

    // 4. Steps
    if (c.stepsKnown && hour >= 17 && c.steps < c.stepTarget * 0.5) {
      out.add(Alert(
        id: 'low_steps',
        severity: Severity.info,
        title: 'Only ${c.steps} steps so far',
        body: 'A 20-minute walk after dinner closes most of the gap.',
      ));
    }

    // 5. Missing logs
    if (c.todayLogs.isEmpty && hour >= 20) {
      out.add(Alert(
        id: 'no_logs',
        severity: Severity.warn,
        title: 'Nothing logged today',
        body: 'Either you did not eat, or you did not log. An honest ledger beats a guess. Log it now.',
      ));
    } else if (hour >= 13 && hour < 20 && !c.todayLogs.any((l) => l.time.hour < 13)) {
      out.add(Alert(
        id: 'no_breakfast',
        severity: Severity.info,
        title: 'No breakfast or lunch logged',
        body: 'What you do not log, you cannot control. Add it now.',
      ));
    }

    // 6 + 7. Promises
    for (final p in c.promises) {
      if (!p.isInEffect(c.now)) continue;
      final brokeToday = p.breaksOn(c.now) > 0;
      if (brokeToday) {
        out.add(Alert(
          id: 'promise_broken_${p.id}',
          severity: Severity.high,
          title: 'Promise broken today: ${p.food}',
          body:
              'Break #${p.breakCount}. Own it, do not hide it. The next craving gets a harder answer from you.',
          promiseId: p.id,
        ));
      } else if (p.daysLeft(c.now) <= 3) {
        out.add(Alert(
          id: 'promise_ending_${p.id}',
          severity: Severity.info,
          title: 'No ${p.food}: ${p.daysLeft(c.now)} days to go',
          body: 'The finish line is close. Do not quit now.',
          promiseId: p.id,
        ));
      }
    }

    // 8. Streak
    var streak = 0;
    for (final d in c.history) {
      if (d.logCount > 0 && d.kcal <= c.kcalTarget * 1.05 && d.kcal >= c.kcalTarget * 0.7) {
        streak++;
      } else {
        break;
      }
    }
    if (streak >= 3 && remaining >= 0) {
      out.add(Alert(
        id: 'streak',
        severity: Severity.info,
        title: 'On budget $streak days running',
        body: 'This is what discipline looks like. Keep today clean as well.',
      ));
    }

    // 9. Health condition trackers
    for (final m in c.conditionMeters) {
      final cur = m.unit == 'mg' ? m.current.round().toString() : m.current.toStringAsFixed(1);
      final tgt = m.target.round().toString();
      if (m.exceeded) {
        out.add(Alert(
          id: 'cond_over_${m.id}',
          severity: Severity.high,
          title: '${m.condition}: ${m.label} limit exceeded',
          body: 'You are at $cur / $tgt ${m.unit} today. Keep the rest of the day light on ${m.label.toLowerCase()}.',
        ));
      } else if (m.nearLimit) {
        out.add(Alert(
          id: 'cond_near_${m.id}',
          severity: Severity.warn,
          title: '${m.condition}: ${m.label} near daily cap',
          body: 'You are already at $cur / $tgt ${m.unit} today.',
        ));
      } else if (!m.isUpperLimit && hour >= 17 && c.todayLogs.isNotEmpty && m.fraction < 0.45) {
        out.add(Alert(
          id: 'cond_low_${m.id}',
          severity: Severity.info,
          title: '${m.condition}: low ${m.label} today',
          body: 'Only $cur / $tgt ${m.unit} so far today.',
        ));
      }
    }

    out.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return out;
  }

  /// The hour of day when you most often snack / eat late (needs 3+ times).
  static int? peakCravingHour(List<LogEntry> logs, int lateHour, DateTime now) {
    final counts = <int, int>{};
    for (final l in logs) {
      if (daysBetween(l.time, now) > 21) continue;
      if (l.meal == 'snack' || isLateNight(l.time, lateHour)) {
        counts[l.time.hour] = (counts[l.time.hour] ?? 0) + 1;
      }
    }
    int? bestHour;
    var bestCount = 0;
    counts.forEach((h, c) {
      if (c > bestCount) {
        bestCount = c;
        bestHour = h;
      }
    });
    return bestCount >= 3 ? bestHour : null;
  }
}
