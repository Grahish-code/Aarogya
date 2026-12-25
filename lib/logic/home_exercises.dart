import 'dart:math' as math;

/// Exercises that need no gym. Calories come from MET values (net of resting),
/// the user's weight and the time one repetition takes, so they are the same
/// every time.
class HomeExercise {
  final String id;
  final String label; // "push-ups"
  final List<String> aliases;
  final double netMet;
  final double secondsPerRep; // for 'reps'; unused for 'seconds' / 'minutes'
  final String unit; // reps | seconds | minutes
  final int maxSuggest; // sensible upper limit in one go
  final bool suggest;

  const HomeExercise(this.id, this.label, this.aliases, this.netMet, this.unit,
      {this.secondsPerRep = 3, this.maxSuggest = 100, this.suggest = true});

  double kcalFor(double amount, double weightKg) {
    final seconds = unit == 'reps'
        ? amount * secondsPerRep
        : (unit == 'seconds' ? amount : amount * 60);
    return netMet * weightKg * seconds / 3600;
  }

  double kcalPerUnit(double weightKg) => kcalFor(1, weightKg);
}

class DoneExercise {
  final HomeExercise ex;
  final double amount; // reps, seconds or minutes
  final double kcal;
  const DoneExercise(this.ex, this.amount, this.kcal);

  String get text {
    final a = amount == amount.roundToDouble() ? amount.round().toString() : amount.toStringAsFixed(1);
    if (ex.unit == 'reps') return '$a ${ex.label}';
    if (ex.unit == 'seconds') {
      return amount >= 60 ? '${(amount / 60).toStringAsFixed(1)} min ${ex.label}' : '$a sec ${ex.label}';
    }
    return '$a min ${ex.label}';
  }
}

class ExerciseSuggestion {
  final String title; // "Brisk walk"
  final String detail; // "35 minutes"
  final double kcal; // about how much it burns
  const ExerciseSuggestion(this.title, this.detail, [this.kcal = 0]);
}

class HomeExercises {
  static const List<HomeExercise> all = [
    HomeExercise('pushup', 'push-ups', ['pushup', 'push up', 'pushups', 'push ups', 'press up', 'press ups'], 6.0, 'reps',
        secondsPerRep: 3, maxSuggest: 40),
    HomeExercise('squat', 'squats', ['squat', 'squats', 'bodyweight squat', 'air squat'], 4.0, 'reps',
        secondsPerRep: 2.5, maxSuggest: 80),
    HomeExercise('jumping_jack', 'jumping jacks', ['jumping jack', 'jumping jacks', 'jumpingjacks', 'star jump'], 7.0, 'reps',
        secondsPerRep: 1.2, maxSuggest: 120),
    HomeExercise('burpee', 'burpees', ['burpee', 'burpees'], 9.0, 'reps', secondsPerRep: 4, maxSuggest: 25),
    HomeExercise('lunge', 'lunges', ['lunge', 'lunges'], 3.5, 'reps', secondsPerRep: 3, maxSuggest: 60),
    HomeExercise('situp', 'sit-ups', ['situp', 'sit up', 'sit ups', 'situps', 'crunch', 'crunches'], 3.0, 'reps',
        secondsPerRep: 2.5, maxSuggest: 60),
    HomeExercise('mountain_climber', 'mountain climbers', ['mountain climber', 'mountain climbers'], 7.0, 'reps',
        secondsPerRep: 1.0, maxSuggest: 120),
    HomeExercise('pullup', 'pull-ups', ['pullup', 'pull up', 'pull ups', 'pullups', 'chin up', 'chin ups'], 6.0, 'reps',
        secondsPerRep: 4, maxSuggest: 15, suggest: false),
    HomeExercise('plank', 'plank', ['plank', 'planks'], 2.5, 'seconds', maxSuggest: 120),
    HomeExercise('skipping', 'skipping rope', ['skipping', 'jump rope', 'skipping rope', 'rope skipping'], 10.0, 'minutes',
        maxSuggest: 15),
    HomeExercise('walk', 'brisk walk', ['brisk walk', 'fast walk', 'power walk', 'walked', 'walking', 'walk'], 3.3, 'minutes',
        maxSuggest: 90),
  ];

  static HomeExercise byId(String id) => all.firstWhere((e) => e.id == id);

  static String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[-_]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _alt(HomeExercise e) {
    final list = [...e.aliases]..sort((a, b) => b.length.compareTo(a.length));
    return list.map(RegExp.escape).join('|');
  }

  /// Finds things like "20 pushups", "did 30 squats and a 1 min plank",
  /// "skipping 5 min". Walking is ignored here: steps are already counted.
  static List<DoneExercise> parse(String text, double weightKg) {
    final t = _norm(text);
    final out = <DoneExercise>[];
    final used = <int>{};
    for (final e in all) {
      if (e.id == 'walk') continue;
      final alt = _alt(e);
      final pre = RegExp(r'(\d+(?:\.\d+)?)\s*(min(?:ute)?s?|sec(?:ond)?s?|reps?|x)?\s*(?:of\s+)?(?:' + alt + r')\b');
      final post = RegExp(r'\b(?:' + alt + r')\s*(?:for|x|of|:)?\s*(\d+(?:\.\d+)?)\s*(min(?:ute)?s?|sec(?:ond)?s?|reps?)?');
      RegExpMatch? m = pre.firstMatch(t);
      var number = m == null ? null : double.tryParse(m.group(1)!);
      var unitWord = m?.group(2);
      if (m == null) {
        m = post.firstMatch(t);
        number = m == null ? null : double.tryParse(m.group(1)!);
        unitWord = m?.group(2);
      }
      if (m == null || number == null || number <= 0) continue;
      if (used.contains(m.start)) continue;
      used.add(m.start);
      var amount = number;
      if (e.unit == 'seconds') {
        if (unitWord != null && unitWord.startsWith('min')) amount = number * 60;
      } else if (e.unit == 'minutes') {
        if (unitWord != null && unitWord.startsWith('sec')) amount = number / 60;
      }
      if (e.unit == 'reps' && amount > 500) continue;
      if (e.unit == 'seconds' && amount > 1800) continue;
      if (e.unit == 'minutes' && amount > 180) continue;
      out.add(DoneExercise(e, amount, e.kcalFor(amount, weightKg)));
    }
    return out;
  }

  /// True when the message mentions a known home exercise at all.
  static bool mentions(String text) {
    final t = _norm(text);
    for (final e in all) {
      if (e.id == 'walk') continue;
      if (RegExp(r'\b(?:' + _alt(e) + r')\b').hasMatch(t)) return true;
    }
    return false;
  }

  static int _round5(double v) => math.max(5, (v / 5).round() * 5);

  /// Up to three ways to burn [kcal]. Home exercises and walking only.
  static List<ExerciseSuggestion> suggest(double kcal, double weightKg) {
    if (kcal < 60) return const [];
    final out = <ExerciseSuggestion>[];
    final walk = byId('walk');
    final wMin = (kcal / walk.kcalPerUnit(weightKg));
    final capped = math.min(kcal, 600.0);

    if (wMin <= walk.maxSuggest) {
      final m = _round5(wMin);
      out.add(ExerciseSuggestion('Brisk walk', '$m minutes', walk.kcalFor(m.toDouble(), weightKg)));
    } else {
      out.add(ExerciseSuggestion('Brisk walk', '${walk.maxSuggest} minutes, then eat lighter at the next meal',
          walk.kcalFor(walk.maxSuggest.toDouble(), weightKg)));
    }

    // Circuit: split the burn evenly over three exercises, cap the reps.
    final circuit = [byId('pushup'), byId('squat'), byId('jumping_jack')];
    final each = capped / circuit.length;
    final parts = <String>[];
    var covered = 0.0;
    for (final e in circuit) {
      var reps = _round5(each / e.kcalPerUnit(weightKg));
      reps = math.min(reps, e.maxSuggest);
      covered += e.kcalFor(reps.toDouble(), weightKg);
      parts.add('$reps ${e.label}');
    }
    var detail = parts.join(' + ');
    if (covered < capped * 0.85) {
      final left = capped - covered;
      final m = _round5(left / walk.kcalPerUnit(weightKg));
      detail += ' + $m min brisk walk';
      covered += walk.kcalFor(m.toDouble(), weightKg);
    }
    out.add(ExerciseSuggestion('Home circuit', detail, covered));

    final rope = byId('skipping');
    final rMin = capped / rope.kcalPerUnit(weightKg);
    if (rMin <= rope.maxSuggest) {
      final m = math.max(2, rMin.round());
      out.add(ExerciseSuggestion('Skipping rope', '$m minutes', rope.kcalFor(m.toDouble(), weightKg)));
    } else {
      final b = byId('burpee');
      final reps = math.min(_round5(capped / b.kcalPerUnit(weightKg)), b.maxSuggest);
      out.add(ExerciseSuggestion('Hard option', '$reps burpees in sets of 5 to 10', b.kcalFor(reps.toDouble(), weightKg)));
    }
    return out;
  }

  /// "about 35 min brisk walk, or 25 push-ups + 30 squats + 40 jumping jacks".
  static String suggestText(double kcal, double weightKg) {
    final s = suggest(kcal, weightKg);
    if (s.isEmpty) return '';
    final b = StringBuffer('To burn about ${kcal.round()} kcal: ');
    b.write(s.map((e) => '${e.title}: ${e.detail} (about ${e.kcal.round()} kcal)').join('. '));
    b.write('.');
    return b.toString();
  }
}
