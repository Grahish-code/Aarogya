import 'dart:math' as math;

import '../core/dates.dart';
import '../models/food_item.dart';
import '../models/log_entry.dart';

/// Three tiers, decided by code, personal to the user's goal and calorie budget.
///
///   healthy  : eat freely, no weekly limit
///   moderate : allowed a few times in any 7 days, then a reminder
///   risky    : avoid; once in 7 days is the most, a repeat gets a hard reminder
class FoodTier {
  static const healthy = 'healthy';
  static const moderate = 'moderate';
  static const risky = 'risky';

  static String label(String t) =>
      t == risky ? 'Risky' : (t == moderate ? 'Moderate' : 'Healthy');
}

class RiskResult {
  final FoodItem food;
  final String tier;
  final double harm; // 0 = harmless, higher = worse
  final double share; // one serving as a share of the daily calorie target
  final String why;
  const RiskResult(this.food, this.tier, this.harm, this.share, this.why);
}

/// One tier-and-limit setting per goal. Lose is strict, gain is relaxed.
class RiskPolicy {
  final double riskyAt;
  final double moderateAt;
  final int moderatePerWeek;
  final int riskyPerWeek;
  const RiskPolicy(this.riskyAt, this.moderateAt, this.moderatePerWeek, this.riskyPerWeek);

  static RiskPolicy forGoal(String goal) {
    switch (goal) {
      case 'lose':
        return const RiskPolicy(1.5, 0.4, 2, 1);
      case 'gain':
        return const RiskPolicy(2.4, 0.9, 3, 1);
      default:
        return const RiskPolicy(1.8, 0.6, 3, 1);
    }
  }
}

class FoodRisk {
  /// How bad each tag is on its own. Several tags add up, capped at [tagCap].
  static const Map<String, double> tagWeight = {
    'junk': 1.0,
    'sugary_drink': 1.0,
    'alcohol': 1.0,
    'sweet': 0.8,
    'fried': 0.7,
  };
  static const double tagCap = 1.5;

  /// A "typical snack" is this share of the day. Bigger servings count more.
  static const double typicalShare = 0.12;
  static const Set<String> goodTags = {'whole', 'protein', 'fruit', 'vegetable', 'pulse'};

  static double tagSum(List<String> tags) {
    var s = 0.0;
    for (final t in tags) {
      s += tagWeight[t] ?? 0;
    }
    return math.min(tagCap, s);
  }

  /// [calTarget] is the user's daily calorie target.
  static RiskResult assess(FoodItem f, {required String goal, required double calTarget}) {
    final pol = RiskPolicy.forGoal(goal);
    final target = calTarget <= 0 ? 1800.0 : calTarget;
    final share = f.kcal / target;
    final tags = tagSum(f.tags);
    final load = (share / typicalShare).clamp(0.5, 2.0).toDouble();
    var harm = tags * load;

    final proteinRich = f.kcal >= 40 && f.protein * 4 / f.kcal >= 0.20;
    final hasGood = f.tags.any(goodTags.contains);
    if (tags > 0 && (proteinRich || hasGood)) harm *= 0.6;

    // Very heavy servings are a problem on a weight-loss plan even without a bad tag.
    if (goal == 'lose' && tags == 0 && !hasGood && !proteinRich) {
      harm += math.max(0.0, share - 0.30) * 4;
    }

    final tier = harm >= pol.riskyAt
        ? FoodTier.risky
        : (harm >= pol.moderateAt ? FoodTier.moderate : FoodTier.healthy);

    final bad = f.tags.where((t) => tagWeight.containsKey(t)).map((t) => t.replaceAll('_', ' ')).toList();
    final pct = (share * 100).round();
    final why = bad.isEmpty
        ? (tier == FoodTier.healthy ? 'no junk, fried or sugary tag' : 'a heavy serving, $pct% of your day')
        : '${bad.join(' + ')}, one serving is $pct% of your day';
    return RiskResult(f, tier, harm, share, why);
  }

  static int _ord(String t) => t == FoodTier.risky ? 2 : (t == FoodTier.moderate ? 1 : 0);
  static String _tierOf(int o) => o >= 2 ? FoodTier.risky : (o == 1 ? FoodTier.moderate : FoodTier.healthy);

  /// The AI's personal rating may move the code's rating by one step at most.
  static String limitShift(String codeTier, String aiTier) {
    final c = _ord(codeTier), a = _ord(aiTier);
    if (a > c) return _tierOf(c + 1);
    if (a < c) return _tierOf(c - 1);
    return codeTier;
  }

  static int weeklyLimit(String tier, String goal) {
    final p = RiskPolicy.forGoal(goal);
    if (tier == FoodTier.risky) return p.riskyPerWeek;
    if (tier == FoodTier.moderate) return p.moderatePerWeek;
    return 9999;
  }

  /// The calorie size at which a food with these tags turns Risky for this user,
  /// or null when it can never reach Risky (for example a fried-only snack).
  static int? riskyFromKcal(double tagsSum, String goal, double calTarget) {
    if (tagsSum <= 0) return null;
    final pol = RiskPolicy.forGoal(goal);
    final needLoad = pol.riskyAt / tagsSum;
    if (needLoad > 2.0) return null;
    return (needLoad * typicalShare * calTarget).round();
  }
}

/// Counts of one food in the last 7 days, taken from the log.
class WeekCount {
  final int total;
  final List<DateTime> days; // dates of the earlier times (not the one being logged now)
  const WeekCount(this.total, this.days);
}

class FoodWatch {
  /// [weekLogs] = every entry from the last 7 days (today included).
  /// [justLoggedIds] = ids of the entries that were just written, so they are not
  /// reported as "earlier".
  static WeekCount count(List<LogEntry> weekLogs, String foodId, {Set<String> justLoggedIds = const {}}) {
    final mine = weekLogs.where((l) => l.hasFood(foodId)).toList();
    final earlier = mine.where((l) => !justLoggedIds.contains(l.id)).toList();
    return WeekCount(mine.length, earlier.map((l) => l.time).toList());
  }

  static String _days(List<DateTime> d) {
    final names = d.map(fmtWeekday).toList();
    return names.isEmpty ? '' : ' (${names.join(', ')})';
  }

  static String _times(int n) => n == 1 ? 'once' : '$n times';

  /// Note after the user LOGGED a food. [wc.total] includes the new entry.
  static String afterLogged(RiskResult r, WeekCount wc, String goal) {
    final name = r.food.name;
    final limit = FoodRisk.weeklyLimit(r.tier, goal);
    final earlier = wc.days.length;
    if (r.tier == FoodTier.risky) {
      if (earlier == 0) {
        return '$name is a risky food for your goal (${r.why}). Avoid it for the rest of this week.';
      }
      return '$name again: you already ate it ${_times(earlier)} in the last 7 days${_days(wc.days)}. '
          'It is risky for your goal. Not again this week.';
    }
    if (r.tier == FoodTier.moderate) {
      if (wc.total > limit) {
        return '$name: that is ${_times(wc.total)} in the last 7 days${_days(wc.days)}, over your limit of $limit a week. '
            'Pick something else next time.';
      }
      return '$name is a moderate food for you: ${wc.total} of $limit allowed this week.';
    }
    return '';
  }

  /// Note when the user says they WANT to eat a food (nothing logged yet).
  static String onCraving(RiskResult r, WeekCount wc, String goal) {
    final name = r.food.name;
    final limit = FoodRisk.weeklyLimit(r.tier, goal);
    final prior = wc.total;
    if (r.tier == FoodTier.risky) {
      if (prior == 0) {
        return '$name is a risky food for your goal (${r.why}). If you still eat it, keep it to one serving and make it the only one this week.';
      }
      return 'You already ate $name ${_times(prior)} in the last 7 days${_days(wc.days)}. '
          'It is risky for your goal. Skip it this week.';
    }
    if (r.tier == FoodTier.moderate) {
      if (prior >= limit) {
        return 'You already had $name ${_times(prior)} in the last 7 days${_days(wc.days)}. '
            'Your limit is $limit a week. Skip it for now.';
      }
      return '$name is a moderate food for you: $prior of $limit used this week, so one more is allowed.';
    }
    return '$name is a healthy choice for your goal. No weekly limit.';
  }
}

/// The answer to "which foods are risky for me?". Built from the same rules,
/// so it is always in line with what the app does when you log or crave.
class FoodGuide {
  static String build({
    required List<FoodItem> foods,
    required String goal,
    required double calTarget,
    required String goalLine,
  }) {
    final pol = RiskPolicy.forGoal(goal);
    final rated = foods.map((f) => FoodRisk.assess(f, goal: goal, calTarget: calTarget)).toList();
    List<String> names(String tier, {int max = 14}) {
      final l = rated.where((r) => r.tier == tier).toList()
        ..sort((a, b) => b.harm.compareTo(a.harm));
      final out = l.take(max).map((r) => r.food.name).toList();
      if (l.length > max) out.add('and ${l.length - max} more');
      return out;
    }

    final b = StringBuffer();
    b.writeln('Food guide for your goal: $goalLine');
    b.writeln('Daily target ${calTarget.round()} kcal. The rating depends on the type of food AND how big one serving is against your day, not on oil alone.');
    b.writeln();

    final risky = names(FoodTier.risky);
    final moderate = names(FoodTier.moderate);
    b.writeln('RISKY (avoid; at most ${pol.riskyPerWeek} a week, a repeat gets a reminder):');
    b.writeln(risky.isEmpty ? 'none in my list right now' : risky.join(', '));
    b.writeln();
    b.writeln('MODERATE (up to ${pol.moderatePerWeek} times in any 7 days):');
    b.writeln(moderate.isEmpty ? 'none in my list right now' : moderate.join(', '));
    b.writeln();
    final healthyCount = rated.where((r) => r.tier == FoodTier.healthy).length;
    b.writeln('HEALTHY (no limit): the other $healthyCount foods in my list, such as dal, roti, eggs, fruit, curd and salad.');
    b.writeln();

    b.writeln('The pattern for you:');
    final both = FoodRisk.riskyFromKcal(FoodRisk.tagCap, goal, calTarget);
    final junk = FoodRisk.riskyFromKcal(1.0, goal, calTarget);
    final sweet = FoodRisk.riskyFromKcal(0.8, goal, calTarget);
    final fried = FoodRisk.riskyFromKcal(0.7, goal, calTarget);
    if (both != null) {
      b.writeln('- Fried junk (vada pav, pani puri type): risky once one serving is over about $both kcal, moderate below that.');
    }
    if (junk != null) {
      b.writeln('- Junk, sugary drinks, alcohol (pizza, burger, cola type): risky over about $junk kcal a serving, moderate below that.');
    }
    if (sweet != null) {
      b.writeln('- Sweets and desserts: risky over about $sweet kcal a serving, moderate below that.');
    }
    b.writeln(fried == null
        ? '- Fried food with nothing else bad against it (samosa, pakora, fried momos): never above moderate for you, but it counts toward the weekly limit.'
        : '- Fried food on its own: risky over about $fried kcal a serving.');
    b.writeln('- Protein-rich or whole foods get a lower rating even if cooked in oil.');
    if (goal == 'lose') {
      b.writeln('- Very large plain meals (over about 30% of your day in one serving) are moderate, not healthy.');
    }
    b.write('Say "I want to eat <food>" before you eat it and I will tell you where it stands this week.');
    return b.toString();
  }
}
