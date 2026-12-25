import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:arogyacharya/core/dates.dart';
import 'package:arogyacharya/logic/day_scorer.dart';
import 'package:arogyacharya/logic/food_quality.dart';
import 'package:arogyacharya/logic/food_search.dart';
import 'package:arogyacharya/logic/intent_parser.dart';
import 'package:arogyacharya/logic/nutrition_calc.dart';
import 'package:arogyacharya/logic/plan_params.dart';
import 'package:arogyacharya/logic/rules_engine.dart';
import 'package:arogyacharya/logic/swap_finder.dart';
import 'package:arogyacharya/models/food_item.dart';
import 'package:arogyacharya/models/promise.dart';
import 'package:arogyacharya/models/user_profile.dart';

UserProfile _profile({
  String sex = 'male',
  int age = 30,
  double h = 175,
  double w = 80,
  String activity = 'light',
  String goal = 'lose',
  double weekly = 0.5,
}) =>
    UserProfile(
      name: 'Test',
      age: age,
      sex: sex,
      heightCm: h,
      weightKg: w,
      targetWeightKg: w - 2,
      activity: activity,
      goal: goal,
      weeklyRateKg: weekly,
      vegetarian: false,
      why: '',
      weakMoments: '',
    );

List<FoodItem> _foods() {
  final raw = jsonDecode(File('assets/foods.json').readAsStringSync()) as List;
  return raw.map((e) => FoodItem.fromJson(e as Map<String, dynamic>)).toList();
}

void main() {
  group('NutritionCalc', () {
    test('BMR uses Mifflin-St Jeor', () {
      expect(NutritionCalc.bmr(_profile()), closeTo(1748.75, 0.01));
    });

    test('moderate loss pace gives a deficit of about 550 kcal', () {
      final t = NutritionCalc.targets(_profile());
      expect(t.tdee, closeTo(2404.5, 1));
      expect(t.calories, 1850);
      expect(t.clamped, false);
    });

    test('calorie floor is enforced', () {
      final t = NutritionCalc.targets(
          _profile(sex: 'female', age: 40, h: 150, w: 45, activity: 'sedentary', weekly: 0.75));
      expect(t.calories, 1200);
      expect(t.clamped, true);
    });

    test('goal warning when target contradicts goal', () {
      final p = _profile().copyWith(targetWeightKg: 90);
      expect(NutritionCalc.goalWarning(p), isNotNull);
    });
  });

  group('FoodQuality', () {
    test('tags decide good and bad', () {
      expect(FoodQuality.classifyParts(['fried'], 300, 5), 'bad');
      expect(FoodQuality.classifyParts(['pulse'], 120, 7), 'good');
      expect(FoodQuality.classifyParts([], 200, 4), 'ok');
    });

    test('high protein density counts as good', () {
      expect(FoodQuality.classifyParts([], 100, 12), 'good');
    });
  });

  group('DayScorer', () {
    const totalsGood = DayTotals(kcal: 1800, good: 900, ok: 700, bad: 200, protein: 90, count: 5);

    test('a clean day is healthy with full marks', () {
      final s = DayScorer.score(
        const DayInput(totals: totalsGood, steps: 9000, promiseBreaks: 0),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      expect(s.total, 100);
      expect(s.verdict, 'healthy');
    });

    test('nothing logged is unlogged, not unfit', () {
      final s = DayScorer.score(
        const DayInput(totals: DayTotals(), steps: 9000, promiseBreaks: 0),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      expect(s.verdict, 'unlogged');
    });

    test('eating far over target is unfit', () {
      final s = DayScorer.score(
        const DayInput(
            totals: DayTotals(kcal: 2800, good: 1400, ok: 1000, bad: 400, protein: 120, count: 6),
            steps: 12000,
            promiseBreaks: 0),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      expect(s.verdict, 'unfit');
    });

    test('eating less than half of target is unfit', () {
      final s = DayScorer.score(
        const DayInput(
            totals: DayTotals(kcal: 800, good: 500, ok: 300, bad: 0, protein: 60, count: 2),
            steps: 9000,
            promiseBreaks: 0),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      expect(s.verdict, 'unfit');
    });

    test('a day of mostly bad calories is unfit even if everything else is perfect', () {
      final s = DayScorer.score(
        const DayInput(
            totals: DayTotals(kcal: 1850, good: 0, ok: 650, bad: 1200, protein: 100, count: 5),
            steps: 9000,
            promiseBreaks: 0),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      expect(s.verdict, 'unfit');
    });

    test('a broken promise costs 10 points', () {
      final clean = DayScorer.score(
        const DayInput(totals: totalsGood, steps: 9000, promiseBreaks: 0),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      final broke = DayScorer.score(
        const DayInput(totals: totalsGood, steps: 9000, promiseBreaks: 1),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      expect(clean.total - broke.total, 10);
    });

    test('low steps lose step points only', () {
      final s = DayScorer.score(
        const DayInput(totals: totalsGood, steps: 0, promiseBreaks: 0),
        PlanBuilder.neutral,
        calTarget: 1850,
        proteinTarget: 100,
      );
      expect(s.stepsPts, 0);
      expect(s.total, 80);
    });
  });

  group('PlanBuilder', () {
    test('AI values are clamped to safe ranges', () {
      final base = PlanBuilder.defaults(_profile());
      final p = PlanBuilder.fromAiJson({
        'maxBadShare': 90, // percent given as a whole number
        'minGoodShare': 0.01,
        'healthyThreshold': 5,
        'stepGoal': 99999,
        'calTolerance': 0.9,
        'rationale': 'test',
      }, base);
      expect(p.maxBadShare, 0.45);
      expect(p.minGoodShare, 0.20);
      expect(p.healthyThreshold, 55);
      expect(p.stepGoal, 20000);
      expect(p.calTolerance, 0.20);
      expect(p.source, 'ai');
    });

    test('percentages written as 25 mean 25%', () {
      final base = PlanBuilder.defaults(_profile());
      final p = PlanBuilder.fromAiJson({'maxBadShare': 25}, base);
      expect(p.maxBadShare, closeTo(0.25, 0.001));
    });

    test('JSON is found inside surrounding text', () {
      final j = PlanBuilder.extractJson('Sure! Here you go:\n{"stepGoal": 9000}\nHope it helps.');
      expect(j?['stepGoal'], 9000);
      expect(PlanBuilder.extractJson('no json here'), isNull);
    });

    test('faster loss pace gives a stricter formula', () {
      final slow = PlanBuilder.defaults(_profile(weekly: 0.25));
      final fast = PlanBuilder.defaults(_profile(weekly: 0.75));
      expect(fast.maxBadShare, lessThan(slow.maxBadShare));
      expect(fast.healthyThreshold, greaterThan(slow.healthyThreshold));
    });
  });

  group('Promise', () {
    final start = DateTime(2026, 11, 1);
    final now = DateTime(2026, 11, 9, 20, 0);

    Promise make({String rule = 'keepDeadline', List<DateTime> breaks = const []}) => Promise(
          id: 'p1',
          food: 'hot chocolate',
          aliases: const ['cocoa'],
          startDate: start,
          durationDays: 30,
          reason: 'sugar',
          breakRule: rule,
          breaks: breaks,
        );

    test('day counting', () {
      final p = make();
      expect(p.dayNumber(now), 9);
      expect(p.daysLeft(now), 21);
      expect(p.isInEffect(now), true);
      expect(p.isExpired(DateTime(2026, 12, 1)), true);
      expect(p.isExpired(DateTime(2026, 11, 30)), false);
    });

    test('keepDeadline keeps the end date after a break', () {
      final p = make(breaks: [DateTime(2026, 11, 5)]);
      expect(p.lastDay, DateTime(2026, 11, 30));
      expect(p.breakCount, 1);
    });

    test('resetTimer restarts from the day of the break', () {
      final p = make(rule: 'resetTimer', breaks: [DateTime(2026, 11, 8)]);
      expect(p.dayNumber(now), 2);
      expect(p.lastDay, DateTime(2026, 12, 7));
    });

    test('matching tolerates typos, aliases and sentences', () {
      final p = make();
      bool m(String text) => PromiseMatcher.matches(p, [text], {});
      expect(m('I am craving hot choclate'), true);
      expect(m('want some cocoa'), true);
      expect(m('craving a samosa'), false);
    });

    test('tag matching blocks a whole group', () {
      final p = Promise(
          id: 'p2',
          food: 'sweets',
          tags: const ['sweet'],
          startDate: start,
          durationDays: 10);
      expect(PromiseMatcher.matches(p, ['gulab jamun'], {'sweet'}), true);
      expect(PromiseMatcher.matches(p, ['roti'], {}), false);
    });
  });

  group('Food search and parsing', () {
    final search = FoodSearch(_foods());

    test('database has the expected size and unique ids', () {
      final foods = _foods();
      expect(foods.length, greaterThan(100));
      expect(foods.map((f) => f.id).toSet().length, foods.length);
    });

    test('aliases and typos are found', () {
      expect(search.search('chapati').first.food.name, 'Roti');
      expect(search.search('hot choclate').first.food.name, 'Hot chocolate');
    });

    test('finds foods mentioned inside a sentence', () {
      final names = search.findMentioned('i am craving hot chocolate').map((f) => f.name);
      expect(names, contains('Hot chocolate'));
    });

    test('parses quantities, units and several items', () {
      final items = FoodSearch.parseEntries('2 roti, 1 katori dal and rice');
      expect(items.length, 3);
      expect(items[0].qty, 2);
      expect(items[0].query, 'roti');
      expect(items[1].query, 'dal');
      expect(items[2].query, 'rice');
      expect(items[2].qty, 1);
    });

    test('parses grams', () {
      final items = FoodSearch.parseEntries('150 g paneer');
      expect(items.single.grams, 150);
      expect(items.single.query, 'paneer');
    });
  });

  group('IntentParser', () {
    test('craving', () {
      expect(IntentParser.parse('craving hot chocolate').type, IntentType.craving);
    });
    test('food log', () {
      final i = IntentParser.parse('I ate 2 roti and dal');
      expect(i.type, IntentType.logFood);
      expect(i.payload, '2 roti and dal');
    });
    test('meal prefix', () {
      final i = IntentParser.parse('breakfast: poha and chai');
      expect(i.type, IntentType.logFood);
      expect(i.meal, 'breakfast');
    });
    test('weight', () {
      final i = IntentParser.parse('weight 72.5 kg');
      expect(i.type, IntentType.weight);
      expect(i.number, 72.5);
    });
    test('exercise', () {
      final i = IntentParser.parse('gym 45 min');
      expect(i.type, IntentType.exercise);
      expect(i.number, 45);
    });
    test('custom food with calories', () {
      final i = IntentParser.parse('paneer roll = 450 kcal');
      expect(i.type, IntentType.customFood);
      expect(i.payload, 'paneer roll');
      expect(i.number, 450);
    });
    test('remember', () {
      final i = IntentParser.parse('remember: I snack at 11 pm');
      expect(i.type, IntentType.remember);
      expect(i.payload, 'I snack at 11 pm');
    });
    test('plain question becomes chat', () {
      expect(IntentParser.parse('what should I eat for dinner?').type, IntentType.chat);
    });
  });

  group('SwapFinder', () {
    final finder =
        SwapFinder.fromJsonString(File('assets/swaps.json').readAsStringSync());

    test('picks the sweet-drink group for hot chocolate', () {
      final s = finder.find('hot chocolate', tags: {'sugary_drink'});
      expect(s, isNotEmpty);
      expect(s.first.name, contains('no sugar'));
    });

    test('vegetarians never get egg options', () {
      final s = finder.find('something else', vegetarian: true, limit: 10);
      expect(s.any((o) => o.egg), false);
    });
  });

  group('RulesEngine', () {
    DayContext ctx({double eaten = 1000, int hour = 14}) => DayContext(
          now: DateTime(2026, 11, 9, hour),
          kcalEaten: eaten,
          kcalTarget: 1850,
          protein: 60,
          proteinTarget: 100,
          steps: 3000,
          stepsKnown: true,
          stepTarget: 8000,
          todayLogs: const [],
          history: const [],
          promises: const [],
          lateHour: 22,
        );

    test('over budget raises a high alert', () {
      final a = RulesEngine.evaluate(ctx(eaten: 2200));
      expect(a.any((x) => x.id == 'over_budget'), true);
    });

    test('on budget does not', () {
      final a = RulesEngine.evaluate(ctx(eaten: 900));
      expect(a.any((x) => x.id == 'over_budget'), false);
    });
  });

  group('dates', () {
    test('daysBetween ignores time of day', () {
      expect(daysBetween(DateTime(2026, 11, 1, 23, 59), DateTime(2026, 11, 2, 0, 1)), 1);
    });
  });
}
