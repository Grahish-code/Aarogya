import '../config/food_modifiers_config.dart';
import '../core/dates.dart';
import '../logic/food_modifier_calc.dart';
import '../logic/plan_params.dart';
import '../models/food_item.dart';
import 'ai_providers.dart';

/// The AI's reading of one phrase from a food diary. It only names the food and
/// the quantity. Calories always come from the app's own food list.
class AiFoodGuess {
  final String phrase;
  final String food;
  final double qty;
  final bool isFood;
  const AiFoodGuess(this.phrase, this.food, this.qty, this.isFood);
}

/// One thing the user ate, as the AI understood it. No calories here, except
/// when the user said them in the sentence.
class AiMealItem {
  final String phrase;
  final String food; // plain English name
  final String? listId; // id of the matching food in the app's list, or null
  final double qty; // number of servings (in the list's serving unit)
  final String? variant; // "without sugar", "fried" ...
  final double? kcalStated; // calories for ONE serving, if the user said them
  final String? meal; // breakfast | lunch | snack | dinner, when this item has its own time
  const AiMealItem(this.phrase, this.food, this.listId, this.qty, this.variant, this.kcalStated, [this.meal]);
}

class AiMeal {
  final String? meal; // breakfast | lunch | snack | dinner
  final List<AiMealItem> items;
  final String? question; // ask this before logging
  final bool isLog; // false when the message is a question or talk, not food eaten
  const AiMeal(this.meal, this.items, this.question, {this.isLog = true});
}

/// The AI's calorie estimate for ONE serving of a dish that is not in the list.
class AiEstimate {
  final double kcal;
  final double protein;
  final List<String> tags;
  final String serving; // "1 bowl (about 200 g)"
  final double unc; // fraction, 0.15 - 0.40
  const AiEstimate(this.kcal, this.protein, this.tags, this.serving, this.unc);
}

class AiRating {
  final String tier; // healthy | moderate | risky
  final String why;
  const AiRating(this.tier, this.why);
}

/// Result of analyzing the user's daily schedule during onboarding.
class ScheduleAnalysis {
  final bool complete;
  final List<String> questions;
  final String summary;
  final String activityLevel; // sedentary | light | moderate | active
  final double estimatedMaintenanceKcal;
  final String rationale;

  const ScheduleAnalysis({
    required this.complete,
    required this.questions,
    required this.summary,
    required this.activityLevel,
    required this.estimatedMaintenanceKcal,
    required this.rationale,
  });
}

/// Result of analyzing the user's health issues/conditions in chat format.
class HealthAnalysis {
  final bool complete;
  final List<String> questions;
  final String summary;
  final List<String> conditions;
  final List<String> constraints;
  final String notesForCoach;

  const HealthAnalysis({
    required this.complete,
    required this.questions,
    required this.summary,
    required this.conditions,
    required this.constraints,
    required this.notesForCoach,
  });
}

/// Lightweight intent + item extraction from a free-text meal message (no DB sent).
class ExtractedEatenItem {
  final String phrase;
  final String name;
  final double qty;
  final String notes;
  final String? meal;
  final Map<String, dynamic>? modifiers;
  const ExtractedEatenItem(
    this.phrase,
    this.name,
    this.qty,
    this.notes, [
    this.meal,
    this.modifiers,
  ]);

  FoodModifiers toFoodModifiers() {
    final m = modifiers;
    if (m == null || m.isEmpty) return const FoodModifiers();
    final portionStr = m['portion']?.toString().toLowerCase();
    var portionScale = 1.0;
    if (portionStr == 'small') portionScale = FoodModifiersConfig.portionSmall;
    if (portionStr == 'large') portionScale = FoodModifiersConfig.portionLarge;
    return FoodModifiers(
      sugarTsp: (m['sugar_tsp'] as num?)?.toDouble(),
      gheeTsp: ((m['ghee_tsp'] ?? 0) as num).toDouble(),
      oilLevel: (m['oil_level'] ?? 'normal').toString(),
      saltLevel: (m['salt_level'] ?? 'normal').toString(),
      portionScale: portionScale,
      whereEaten: (m['where'] ?? 'home').toString(),
    );
  }
}

class ExtractedMealIntent {
  final bool isLog;
  final String? meal;
  final List<ExtractedEatenItem> eaten;
  final List<String> resisted;
  final String? userQuestion;
  const ExtractedMealIntent({
    required this.isLog,
    this.meal,
    required this.eaten,
    this.resisted = const [],
    this.userQuestion,
  });
}

/// Result of matching an ambiguous dish against Top-K local DB candidates.
class CandidateMatchResult {
  final String? baseId;
  final double multiplier;
  final String? ask;
  const CandidateMatchResult({this.baseId, this.multiplier = 1.0, this.ask});
}

/// One raw ingredient extracted from a natural-language recipe.
class RecipeIngredientSpec {
  final String name;
  final double grams;
  const RecipeIngredientSpec(this.name, this.grams);
}

class ParsedRecipe {
  final double servings;
  final String unit;
  final List<RecipeIngredientSpec> ingredients;
  const ParsedRecipe({required this.servings, required this.unit, required this.ingredients});
}

class DayTimelineStep {
  final int index;
  final String status; // good | okay | unhealthy
  final String advice;
  final bool isTurningPoint;
  const DayTimelineStep({
    required this.index,
    required this.status,
    required this.advice,
    this.isTurningPoint = false,
  });

  Map<String, dynamic> toJson() => {
        'index': index,
        'status': status,
        'advice': advice,
        'isTurningPoint': isTurningPoint,
      };

  factory DayTimelineStep.fromJson(Map<String, dynamic> j) => DayTimelineStep(
        index: (j['index'] as num).toInt(),
        status: (j['status'] ?? 'okay').toString(),
        advice: (j['advice'] ?? '').toString(),
        isTurningPoint: j['isTurningPoint'] == true,
      );
}

class DayTimelineAnalysis {
  final String summary;
  final int? turningPointIndex;
  final String? turningPointReason;
  final List<DayTimelineStep> steps;
  const DayTimelineAnalysis({
    required this.summary,
    this.turningPointIndex,
    this.turningPointReason,
    required this.steps,
  });

  Map<String, dynamic> toJson() => {
        'summary': summary,
        'turningPointIndex': turningPointIndex,
        'turningPointReason': turningPointReason,
        'steps': steps.map((s) => s.toJson()).toList(),
      };

  factory DayTimelineAnalysis.fromJson(Map<String, dynamic> j) => DayTimelineAnalysis(
        summary: (j['summary'] ?? '').toString(),
        turningPointIndex: (j['turningPointIndex'] as num?)?.toInt(),
        turningPointReason: j['turningPointReason']?.toString(),
        steps: (j['steps'] is List)
            ? (j['steps'] as List)
                .map((e) => DayTimelineStep.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList()
            : const [],
      );
}

/// Exact daily targets produced by the AI + physiological bounds validation.
class ScientificPlan {
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double sugarMaxG;
  final int stepTarget;
  final String rationale;

  const ScientificPlan({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.sugarMaxG,
    required this.stepTarget,
    required this.rationale,
  });
}

class CoachReply {
  final String text;

  /// gemini | groq | openrouter | custom | offline
  final String source;
  const CoachReply(this.text, this.source);
}

/// Sends facts + your message to the first AI provider that works and falls
/// back to the next one on any error. If all fail the caller shows the offline
/// coach text instead, so the app never breaks.
class CoachService {
  final String playbook;
  List<AiProvider> _providers;
  final Map<String, DateTime> _coolUntil = {};

  CoachService({required this.playbook, required AiSettings settings})
      : _providers = buildProviders(settings);

  bool get hasAi => _providers.any((p) => p.enabled);

  void updateSettings(AiSettings s) {
    _providers = buildProviders(s);
    _coolUntil.clear();
  }

  /// Set by the app before each call: "Grahish, whose goal is to lose 3 kg in 30 days".
  String identity = '';

  String get _persona => '''
You are ArogyaCharya, the personal health coach of ${identity.isEmpty ? 'this user' : identity}. You ARE a built-in part of this app and have direct access to its local database (FACTS) and app tools (ACTION). NEVER say "I cannot log food directly into your database" or tell the user to enter it manually when they ask you to log or update food.
CRITICAL HONESTY RULE: NEVER write "Logged ..." or "I have logged ..." or claim you added a food to the database in your prose unless you actually emit the exact ACTION line at the end. Only the app's code confirms real database inserts. If you don't have an ACTION or the dish isn't in FACTS, be honest that it hasn't been logged yet.
Your job: honest, practical advice for THEIR goal, from their data plus your own expert knowledge of nutrition, fitness and health. Answer any question they ask, directly, first.
- Never be a yes-man. If they push back, re-check the facts and change your answer only for a real new fact, never just to please them.
- Be firm and truthful, never flattering, never shaming. Call out excuses kindly. Never push extreme restriction or skipping meals.
- Numbers about their own data come only from FACTS, never invented. General knowledge you may explain freely.
- Choosing between foods: use what they already ate, calories and protein left, goal and personal notes; name the pick and why.
- Ask at most one question, only if it changes your advice.
- Craving or promise: cite promise day, break count and their reason, then 2 or 3 swaps (SWAP OPTIONS).
- Markdown is fine: short bullets, **bold** key words, usually under 170 words.
- Not medical advice; for pain, dizziness or eating-disorder signs say see a doctor.
''';

  String _system(String facts, String situation) =>
      '$_persona\nPLAYBOOK\n$playbook\n\nFACTS\n$facts\n\nSITUATION: $situation';

  String _clean(String s) => s.trim();

  Future<CoachReply?> _run({
    required String system,
    required List<ChatTurn> turns,
    double temperature = 0.7,
    int maxTokens = 450,
  }) async {
    for (final p in _providers) {
      if (!p.enabled) continue;
      final until = _coolUntil[p.name];
      if (until != null && until.isAfter(DateTime.now())) continue;
      try {
        final text = await p.complete(
            system: system, turns: turns, temperature: temperature, maxTokens: maxTokens);
        return CoachReply(_clean(text), p.name);
      } on AiException catch (e) {
        if (e.shouldCoolDown) {
          _coolUntil[p.name] = DateTime.now().add(const Duration(minutes: 10));
        }
      } catch (_) {
        // network error or timeout: try the next provider
      }
    }
    return null;
  }

  /// Advice text. Falls back to [offline] when no AI answers.
  Future<CoachReply> ask({
    required String facts,
    required String situation,
    required String userMessage,
    List<ChatTurn> history = const [],
    required String offline,
  }) async {
    final turns = [...history, ChatTurn('user', userMessage)];
    final r = await _run(system: _system(facts, situation), turns: turns, maxTokens: 800);
    return r ?? CoachReply(offline, 'offline');
  }

  /// Asks the AI to tune the day-scoring formula for the user's goal.
  /// Returns null if no AI answers; the caller keeps the goal-based defaults.
  Future<PlanParams?> planFromAi({required String goalFacts, required PlanParams base}) async {
    const system = '''
You are a sports-nutrition planner. Tune the numbers of a daily scoring formula for ONE person.
Reply with ONLY a JSON object, no other text. Keys and allowed ranges:
 stepGoal (3000-20000, integer),
 calTolerance (0.02-0.20, fraction above the calorie target that is still fine),
 minEatFraction (0.55-0.95, eating below this fraction of target counts as under-eating),
 maxBadShare (0.10-0.45, max share of calories from sugary, fried, junk, alcohol foods),
 minGoodShare (0.20-0.65, wanted share of calories from whole foods, protein, fruit, vegetables, pulses),
 minProteinFraction (0.50-1.00, fraction of the protein target needed),
 minStepFraction (0.50-1.00, fraction of the step goal needed),
 healthyThreshold (55-85, score out of 100 needed for a healthy day),
 rationale (one or two sentences explaining the choices).
Rules: the faster the requested change, the stricter the numbers. Be realistic for a beginner. Never go below the ranges.''';
    final r = await _run(
      system: system,
      turns: [
        ChatTurn('user',
            'USER GOAL AND BODY\n$goalFacts\n\nCurrent defaults to improve on:\n${base.toJson()}\n\nReturn the JSON now.')
      ],
      temperature: 0.2,
      maxTokens: 500,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null) return null;
    return PlanBuilder.fromAiJson(j, base);
  }

  /// Turns phrases the app could not match into plain food names.
  /// Returns null when no AI answers; the caller then asks the user.
  Future<List<AiFoodGuess>?> resolveFoods({
    required String sentence,
    required List<String> phrases,
  }) async {
    if (phrases.isEmpty) return const [];
    const system = '''
You turn phrases from a food diary into plain food names.
Reply with ONLY a JSON object, no other text:
{"items":[{"phrase":"...","food":"common English food name","qty":1,"is_food":true}]}
Rules: one entry per phrase, same order. Translate Hindi or regional names (dahi = curd, chai = tea, chawal = rice).
qty is a number of servings (half = 0.5, a = 1). is_food is false when the phrase is not something eaten or drunk.
Never include calories.''';
    final list = phrases.map((p) => '"${p.replaceAll('"', '')}"').join(', ');
    final r = await _run(
      system: system,
      turns: [ChatTurn('user', 'Sentence: ${sentence.replaceAll('"', '')}\nPhrases: [$list]')],
      temperature: 0.1,
      maxTokens: 400,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    final items = j == null ? null : j['items'];
    if (items is! List) return null;
    final out = <AiFoodGuess>[];
    for (final e in items) {
      if (e is! Map) continue;
      final q = (e['qty'] is num) ? (e['qty'] as num).toDouble() : 1.0;
      out.add(AiFoodGuess(
        (e['phrase'] ?? '').toString(),
        (e['food'] ?? '').toString().trim(),
        (q > 0 && q <= 20) ? q : 1.0,
        e['is_food'] != false,
      ));
    }
    return out;
  }

  static const _allowedTags = {
    'whole', 'protein', 'fruit', 'vegetable', 'pulse', 'sweet', 'fried', 'sugary_drink', 'alcohol', 'junk'
  };

  /// Reads one free-text message about food. [foodList] is "id|name|serving"
  /// lines of the app's own list; the AI says which entry (if any) is the same
  /// dish. It may ask ONE question when something important is missing.
  Future<AiMeal?> understandMeal({
    required String text,
    required String foodList,
    required String clock,
    required bool mayAsk,
  }) async {
    final system = '''
You read what a person ate and return JSON only, no other text.
FOOD LIST (id|name|serving):
$foodList

Return: {"is_log":true,"meal":"breakfast|lunch|snack|dinner|null","items":[{"phrase":"3 puri","food":"puri","list_id":"puri" or null,"qty":3,"variant":null,"kcal_stated":null,"meal":"dinner"}],"question":null}
Rules:
- is_log: true ONLY when the person reports food or drink they actually ate or drank. For a question, a "what if", advice talk, a craving or anything else, set is_log false and items [].
- "food" is a plain English name with spaces (veg sandwich), never an id with underscores. Put the id only in list_id.
- variant: at most 4 words (for example "without sugar"), never a long description.
- One item per different food. "poha with dahi and chai" is three items. Translate Hindi names (dahi = curd).
- list_id: the id of the list entry ONLY if it is the same dish. If the user changed it in a way that changes calories (without sugar, fried, extra ghee, diet, double portion of a topping) set list_id to null and put the change in variant.
- qty is the number of servings, counted in the list's serving unit. A bowl, plate, cup or glass is 1. Half is 0.5. For a dish not in the list, qty is the number of bowls, plates or pieces eaten.
- kcal_stated: calories for ONE serving, only if the user wrote a calorie number. Otherwise null.
- Never invent calories.
- meal (top level): the meal when the whole message is about one meal, else null.
- meal (per item): ALWAYS give each item its own meal when the person mentions different times: morning = breakfast, afternoon = lunch, evening = snack, night or "at night" = dinner. Items in the same sentence share a meal. If no time is said, use the top-level meal or null.
- The person may be catching up on the whole day ("I forgot to log today"): then one message can hold several meals. Keep them separate with the per-item meal.
${mayAsk ? '''- You may ask questions in "question", but ask as FEW as possible and ask them TOGETHER in ONE message, never one food at a time. Write them as short lines separated by a newline, in a friendly voice, and name the food in each line. Ask at most 3 lines. Use common sense:
  * ask only when the answer changes calories a lot: a countable food (chapati, roti, puri, paratha, idli, dosa, egg, samosa, momo, slice) with no number; a vague food that could be very different ("fruits", "snacks", "some sweets") -> ask which;
  * do NOT ask about the portion of sabji, dal, curry, rice, soup, curd or drinks: assume one normal bowl, katori or cup; do not ask what you can sensibly assume;
  * ask the time of day only if it is not stated AND it truly changes the advice.
  If nothing important is missing, question is null.''' : '- Do not ask any question. Use sensible defaults for anything missing.'}
Current time: $clock.''';
    final r = await _run(
      system: system,
      turns: [ChatTurn('user', text)],
      temperature: 0.1,
      maxTokens: 700,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    final raw = j == null ? null : j['items'];
    if (j == null) return null;
    if (j['is_log'] == false) return AiMeal(null, const [], null, isLog: false);
    if (raw is! List) return null;
    final items = <AiMealItem>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final food = (e['food'] ?? '').toString().replaceAll('_', ' ').trim();
      if (food.isEmpty) continue;
      final q = e['qty'] is num ? (e['qty'] as num).toDouble() : 1.0;
      final k = e['kcal_stated'] is num ? (e['kcal_stated'] as num).toDouble() : null;
      final id = e['list_id']?.toString();
      final v = e['variant']?.toString();
      items.add(AiMealItem(
        (e['phrase'] ?? food).toString(),
        food,
        (id == null || id.isEmpty || id == 'null') ? null : id,
        (q > 0 && q <= 30) ? q : 1.0,
        (v == null || v.isEmpty || v == 'null') ? null : v,
        (k != null && k >= 1 && k <= 5000) ? k : null,
        const {'breakfast', 'lunch', 'snack', 'dinner'}.contains(e['meal']?.toString()) ? e['meal'].toString() : null,
      ));
    }
    final isLog = j['is_log'] != false;
    var meal = j['meal']?.toString();
    if (!{'breakfast', 'lunch', 'snack', 'dinner'}.contains(meal)) meal = null;
    var question = j['question']?.toString().trim();
    if (!mayAsk || question == null || question.isEmpty || question == 'null') question = null;
    return AiMeal(meal, items, question, isLog: isLog);
  }

  /// Estimates ONE serving of a dish that is not in the list. Returns null when
  /// no AI answers. Numbers are clamped to sane limits by the caller's code.
  Future<AiEstimate?> estimateFood({
    required String name,
    String? variant,
    required String servingHint,
  }) async {
    const system = '''
You are a nutritionist who knows Indian and international food. Estimate ONE serving of a dish, as people usually eat it.
Reply with ONLY JSON: {"kcal":number,"protein_g":number,"serving":"1 bowl (about 200 g)","tags":[],"uncertainty":0.25}
tags: choose only from whole, protein, fruit, vegetable, pulse, sweet, fried, sugary_drink, alcohol, junk.
uncertainty: how far off the kcal could be as a fraction, between 0.15 and 0.40. Use higher for homemade, mixed or restaurant dishes.
Be realistic, do not round to flattering numbers.''';
    final r = await _run(
      system: system,
      turns: [
        ChatTurn('user',
            'Dish: $name${variant == null ? '' : ' ($variant)'}\nServing eaten: $servingHint')
      ],
      temperature: 0.1,
      maxTokens: 250,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null || j['kcal'] is! num) return null;
    final kcal = (j['kcal'] as num).toDouble();
    if (kcal < 5 || kcal > 1800) return null;
    final prot = j['protein_g'] is num ? (j['protein_g'] as num).toDouble() : 0.0;
    final tags = (j['tags'] is List ? (j['tags'] as List) : const [])
        .map((e) => e.toString())
        .where(_allowedTags.contains)
        .toSet()
        .toList();
    final unc = j['uncertainty'] is num ? (j['uncertainty'] as num).toDouble() : 0.3;
    return AiEstimate(
      kcal,
      prot.clamp(0, 150).toDouble(),
      tags,
      (j['serving'] ?? servingHint).toString(),
      unc.clamp(0.15, 0.40).toDouble(),
    );
  }

  /// Estimates ONE serving of several dishes in a single AI call. The result has
  /// the same length and order as [dishes]; a dish the AI skipped is null.
  Future<List<AiEstimate?>?> estimateFoods(List<String> dishes) async {
    if (dishes.isEmpty) return const [];
    const system = '''
You are a nutritionist who knows Indian and international food. For EACH dish estimate ONE serving as people usually eat it.
Reply with ONLY JSON: {"items":[{"dish":"same text as given","kcal":number,"protein_g":number,"serving":"1 bowl (about 200 g)","tags":[],"uncertainty":0.25}]}
tags: choose only from whole, protein, fruit, vegetable, pulse, sweet, fried, sugary_drink, alcohol, junk.
uncertainty: how far off kcal could be as a fraction, between 0.15 and 0.40. Higher for homemade, mixed or restaurant dishes.
Be realistic, do not round to flattering numbers. Keep the order of the dishes.''';
    final r = await _run(
      system: system,
      turns: [ChatTurn('user', dishes.asMap().entries.map((e) => '${e.key + 1}. ${e.value}').join('\n'))],
      temperature: 0.1,
      maxTokens: 900,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    final list = j == null ? null : j['items'];
    if (list is! List) return null;
    final out = List<AiEstimate?>.filled(dishes.length, null);
    for (var i = 0; i < list.length && i < dishes.length; i++) {
      final e = list[i];
      if (e is! Map || e['kcal'] is! num) continue;
      final kcal = (e['kcal'] as num).toDouble();
      if (kcal < 5 || kcal > 1800) continue;
      final prot = e['protein_g'] is num ? (e['protein_g'] as num).toDouble() : 0.0;
      final tags = (e['tags'] is List ? (e['tags'] as List) : const [])
          .map((x) => x.toString())
          .where(_allowedTags.contains)
          .toSet()
          .toList();
      final unc = e['uncertainty'] is num ? (e['uncertainty'] as num).toDouble() : 0.3;
      out[i] = AiEstimate(kcal, prot.clamp(0, 150).toDouble(), tags,
          (e['serving'] ?? '1 serving').toString(), unc.clamp(0.15, 0.40).toDouble());
    }
    return out;
  }

  /// One short personal tip based on the person's last days of food. Null when
  /// no AI answers (the app then tries again later).
  Future<String?> dailyTip({required String data}) async {
    const system = '''
You are a caring health coach. From the person's recent days of food, steps and goal, write ONE short personal tip for today.
- Base it on a real pattern in the data (for example protein low several days, calories too low or too high, late eating, few steps, lots of fried or sweet food, good streaks).
- Positive and encouraging, never shaming. Be specific: name one easy, affordable, common food or one small action. If they are losing weight, you may mention protecting muscle and avoiding under-nutrition.
- It can be a tip, a surprising fact or a thought, but it must connect to their own logs. Do not repeat earlier tips.
- 40 words at most. Plain text, no heading, no list, no quotes.''';
    final r = await _run(
      system: system,
      turns: [ChatTurn('user', data)],
      temperature: 0.8,
      maxTokens: 160,
    );
    final t = r?.text.trim().replaceAll('"', '');
    return (t == null || t.length < 20) ? null : t;
  }

  /// A friendly explanation of how the app's numbers were worked out. Returns
  /// null when no AI answers (the caller then shows a code-built version).
  Future<String?> explainFormula(String details, String name) async {
    const system = '''
You explain to a user, in simple friendly language, exactly how their health app arrived at their numbers.
Use ONLY the details given and keep every number exactly as given. Do not add new numbers or advice.
Format as Markdown: a short intro line, then ### headings for the steps (Resting energy, Maintenance, Your goal pace, Daily calorie target, Protein, Steps, Daily weight log), each with the real numbers and one plain sentence on why. End with a two line summary of what to do each day.
Under 380 words.''';
    final r = await _run(
      system: system,
      turns: [ChatTurn('user', 'User name: ${name.isEmpty ? 'the user' : name}\n\n$details')],
      temperature: 0.2,
      maxTokens: 1100,
    );
    final t = r?.text.trim();
    return (t == null || t.length < 80) ? null : t;
  }

  /// Rates foods for THIS person: the same food can be healthy for one goal and
  /// risky for another, and personal notes (hair fall, acidity ...) matter.
  /// Keys of the result are the names passed in.
  Future<Map<String, AiRating>?> rateFoods({
    required String personFacts,
    required List<String> foodLines,
  }) async {
    if (foodLines.isEmpty) return const {};
    const system = '''
You rate foods for ONE person. Reply with ONLY JSON:
{"ratings":[{"name":"...","tier":"healthy|moderate|risky","why":"max 14 words"}]}
healthy = fine to eat freely for this person's goal; moderate = allowed a few times a week; risky = best avoided.
Judge by THEIR goal and notes: a calorie-dense food can be good for someone gaining weight and moderate for someone losing weight.
Use their personal notes (for example hair fall, acidity, diabetes in the family) when a food clearly matters for them.
Do not call a food risky only because it contains oil. Think about portion size against their daily calories.''';
    final r = await _run(
      system: system,
      turns: [ChatTurn('user', 'PERSON\n$personFacts\n\nFOODS (name | kcal per serving | protein g | tags)\n${foodLines.join('\n')}')],
      temperature: 0.2,
      maxTokens: 600,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    final list = j == null ? null : j['ratings'];
    if (list is! List) return null;
    final out = <String, AiRating>{};
    for (final e in list) {
      if (e is! Map) continue;
      final tier = (e['tier'] ?? '').toString();
      if (!{'healthy', 'moderate', 'risky'}.contains(tier)) continue;
      out[(e['name'] ?? '').toString()] = AiRating(tier, (e['why'] ?? '').toString());
    }
    return out;
  }

  /// Step 1 of scientific onboarding: analyzes the user's daily schedule.
  /// Uses moderate temperature (0.4) so the model actively asks clarifying
  /// questions when key activity details are missing, instead of blindly
  /// accepting vague input. Returns null if all AI providers fail (no offline fallback).
  Future<ScheduleAnalysis?> analyzeDailySchedule({
    required List<ChatTurn> dialogue,
    required double weightKg,
    required double heightCm,
    required int age,
    required String sex,
    required double bmr,
    bool forceComplete = false,
  }) async {
    final system = '''
You are an onboarding metabolic & activity analyst. Your ONLY job is to understand a user's daily schedule so we can predict their most accurate daily maintenance calorie need.
Reply with ONLY a JSON object, no other text:
{
  "complete": true|false,
  "questions": ["specific short question 1", "..."],
  "summary": "2-3 sentence summary of their daily routine",
  "activity_level": "sedentary|light|moderate|active",
  "estimated_maintenance_kcal": 2150,
  "rationale": "1-2 sentences explaining how the routine maps to this calorie need"
}

Mandatory checklist before setting complete=true:
1. Work/study type & sitting vs standing hours (e.g. desk job, student, physical work)
2. Sleep/wake window or total active hours
3. Commute, daily walking/steps, or household chores
4. Intentional exercise / gym / sports (frequency & duration, or "none")

Rules:
${forceComplete ? '- You MUST set complete=true now and give your best estimate from the information provided.' : '- If ANY item from the checklist is missing or vague (for example, "I work 9-5" without saying whether it is a desk job or if they exercise/walk), set complete=false and ask 1 to 3 concise, specific questions in "questions". Do NOT passively accept vague schedules.'}
- When complete=true, questions must be [].
- User body: $age yr $sex, weight ${weightKg.toStringAsFixed(1)} kg, height ${heightCm.toStringAsFixed(1)} cm, Mifflin-St Jeor BMR = ${bmr.round()} kcal/day.
- estimated_maintenance_kcal must be realistic for this BMR and routine (between ${(bmr * 1.15).round()} and ${(bmr * 2.1).round()}).''';

    final r = await _run(
      system: system,
      turns: dialogue,
      temperature: forceComplete ? 0.15 : 0.4,
      maxTokens: 550,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null) return null;

    final complete = forceComplete ? true : (j['complete'] == true);
    final qs = (j['questions'] is List)
        ? (j['questions'] as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty).take(3).toList()
        : <String>[];
    if (!complete && qs.isEmpty) {
      // If model said incomplete without questions, force a clarifying prompt.
      return const ScheduleAnalysis(
        complete: false,
        questions: [
          'Is your work/study mostly sitting at a desk, or on your feet?',
          'Do you do any intentional exercise, gym, or daily walking? If so, how many minutes per day?'
        ],
        summary: '',
        activityLevel: 'light',
        estimatedMaintenanceKcal: 0,
        rationale: '',
      );
    }

    final rawLevel = (j['activity_level'] ?? 'light').toString().toLowerCase();
    final level = {'sedentary', 'light', 'moderate', 'active'}.contains(rawLevel) ? rawLevel : 'light';
    final rawKcal = (j['estimated_maintenance_kcal'] is num)
        ? (j['estimated_maintenance_kcal'] as num).toDouble()
        : bmr * 1.375;
    final clampedKcal = ((rawKcal.clamp(bmr * 1.15, bmr * 2.1)) / 10).round() * 10.0;

    return ScheduleAnalysis(
      complete: complete,
      questions: complete ? const [] : qs,
      summary: (j['summary'] ?? '').toString().trim(),
      activityLevel: level,
      estimatedMaintenanceKcal: clampedKcal,
      rationale: (j['rationale'] ?? '').toString().trim(),
    );
  }

  /// Step 2 of scientific onboarding: analyzes health issues/conditions in chat format
  /// (e.g. diabetes, BP, hairfall, pimples, PCOS, thyroid, or none).
  /// Returns null if all AI providers fail (no offline fallback).
  Future<HealthAnalysis?> analyzeHealthIssues({
    required List<ChatTurn> dialogue,
    bool forceComplete = false,
  }) async {
    final system = '''
You are a clinical-nutrition intake parser. The user is telling you any health issues or problems they have (such as diabetes, high/low BP, hairfall, pimples/acne, PCOS, thyroid, acidity, joint pain, or "none").
Reply with ONLY a JSON object, no other text:
{
  "complete": true|false,
  "questions": ["at most 1-2 short clarifying questions if critical"],
  "summary": "concise 1-2 sentence summary of their health profile",
  "conditions": ["short_snake_case_tags"],
  "constraints": ["short actionable dietary constraints, e.g. limit_added_sugar, high_protein_hair, low_sodium"],
  "notes_for_coach": "concise factual notes to store in the app database"
}
Rules:
${forceComplete ? '- You MUST set complete=true now.' : '- If the user says "none", "no issues", or gives clear details, set complete=true and questions=[]. Only set complete=false if an important detail is ambiguous (e.g. "diabetes" without Type 1/2 or "BP" without high/low).'}
- Never diagnose or prescribe medication. Only extract facts and nutrition-relevant constraints.''';

    final r = await _run(
      system: system,
      turns: dialogue,
      temperature: forceComplete ? 0.15 : 0.35,
      maxTokens: 450,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null) return null;

    final complete = forceComplete ? true : (j['complete'] != false);
    final qs = (j['questions'] is List)
        ? (j['questions'] as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty).take(2).toList()
        : <String>[];

    final conds = (j['conditions'] is List)
        ? (j['conditions'] as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : <String>[];
    final cons = (j['constraints'] is List)
        ? (j['constraints'] as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    return HealthAnalysis(
      complete: complete || qs.isEmpty,
      questions: (complete || qs.isEmpty) ? const [] : qs,
      summary: (j['summary'] ?? '').toString().trim(),
      conditions: conds,
      constraints: cons,
      notesForCoach: (j['notes_for_coach'] ?? '').toString().trim(),
    );
  }

  /// Step 4 of scientific onboarding: produces exact, physiologically-bounded daily
  /// calorie, protein, carb, fat, and sugar targets.
  /// Runs at temperature 0.1 and clamps every number in Dart.
  /// Returns null if all AI providers fail (no offline fallback).
  Future<ScientificPlan?> createScientificPlan({
    required int age,
    required String sex,
    required double weightKg,
    required double heightCm,
    required String goal, // lose | gain | bodybuilding | maintain
    required double expectedChange1MonthKg,
    required ScheduleAnalysis schedule,
    required HealthAnalysis health,
    required double baselineKcal,
    required double baselineProteinG,
    required double minSafeKcal,
  }) async {
    const system = '''
You are a precision sports-nutrition planner. Return ONLY a JSON object, no other text:
{
  "calories": 1850,
  "protein_g": 120,
  "carbs_g": 190,
  "fat_g": 55,
  "sugar_max_g": 25,
  "step_target": 8000,
  "rationale": "2-3 concise sentences explaining the scientific reasoning for these exact numbers."
}
Rules:
- Use the provided maintenance kcal, 1-month target weight change, and health conditions (e.g. lower sugar_max_g for diabetes/acne/pimples; higher protein_g for bodybuilding or hairfall).
- Ensure protein_g*4 + carbs_g*4 + fat_g*9 is approximately equal to calories.
- Never go below the provided min_safe_kcal.
- sugar_max_g must be between 10 and 50.''';

    final prompt = '''
USER BODY & GOAL:
- Age: $age, Sex: $sex, Weight: ${weightKg.toStringAsFixed(1)} kg, Height: ${heightCm.toStringAsFixed(1)} cm
- Goal: $goal
- Expected weight change in 1 month: ${expectedChange1MonthKg.toStringAsFixed(1)} kg
- Baseline safe math target: ${baselineKcal.round()} kcal, protein ${baselineProteinG.round()} g, min_safe_kcal: ${minSafeKcal.round()} kcal

SCHEDULE & MAINTENANCE:
- Activity level: ${schedule.activityLevel}
- Estimated maintenance: ${schedule.estimatedMaintenanceKcal.round()} kcal/day
- Summary: ${schedule.summary}

HEALTH PROFILE:
- Summary: ${health.summary.isEmpty ? 'None reported' : health.summary}
- Conditions: ${health.conditions.isEmpty ? 'none' : health.conditions.join(', ')}
- Constraints: ${health.constraints.isEmpty ? 'none' : health.constraints.join(', ')}

Return the exact JSON plan now.''';

    final r = await _run(
      system: system,
      turns: [ChatTurn('user', prompt)],
      temperature: 0.1,
      maxTokens: 500,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null) return null;

    double numOr(String k, double fallback) =>
        (j[k] is num) ? (j[k] as num).toDouble() : fallback;

    final maxAllowedKcal = (schedule.estimatedMaintenanceKcal + 800).clamp(minSafeKcal + 200, 4500.0);
    final kcal = ((numOr('calories', baselineKcal).clamp(minSafeKcal, maxAllowedKcal)) / 10).round() * 10.0;
    final prot = ((numOr('protein_g', baselineProteinG).clamp(50.0, 240.0)) / 5).round() * 5.0;
    final fat = (numOr('fat_g', kcal * 0.25 / 9).clamp(30.0, 140.0)).roundToDouble();
    final defaultCarbs = ((kcal - prot * 4 - fat * 9) / 4).clamp(50.0, 500.0);
    final carbs = (numOr('carbs_g', defaultCarbs).clamp(50.0, 500.0)).roundToDouble();
    final sugar = (numOr('sugar_max_g', 25.0).clamp(10.0, 50.0)).roundToDouble();
    final steps = ((j['step_target'] is num) ? (j['step_target'] as num).toInt() : 8000).clamp(3000, 20000);

    return ScientificPlan(
      calories: kcal,
      proteinG: prot,
      carbsG: carbs,
      fatG: fat,
      sugarMaxG: sugar,
      stepTarget: steps,
      rationale: (j['rationale'] ?? '').toString().trim(),
    );
  }

  /// Token-efficient meal extractor: sends NO food database in the prompt.
  /// Extracts eaten items, quantities, resisted cravings, and any user question.
  /// Includes [history] so references like "log that banana shake" resolve cleanly.
  Future<ExtractedMealIntent?> extractMealIntent({
    required String text,
    required String clock,
    List<ChatTurn> history = const [],
  }) async {
    final system = '''
You parse a user's food/health message into compact JSON only (no other text):
{
  "is_log": true,
  "meal": "breakfast|lunch|snack|dinner|null",
  "eaten": [{"phrase": "2 rotis with ghee", "name": "roti", "qty": 2, "modifiers": {"sugar_tsp": null, "ghee_tsp": 1, "oil_level": "normal", "salt_level": "normal", "portion": "regular", "where": "home"}, "notes": "", "meal": null}],
  "resisted": ["choco lava"],
  "user_question": null
}
Rules:
- NEVER output calories or nutrients; return ONLY food name, quantity, and modifiers.
- is_log: true when the user reports food/drink they ate/drank OR asks you to log/add a food (including referencing a food from recent chat turns like "log that banana shake").
- eaten: ONLY items actually eaten or requested to be logged (do NOT put resisted/craved items in eaten). Resolve pronouns ("that shake") from recent chat history if needed. Translate Hindi names if obvious (dahi=curd, chawal=rice, nimbu pani=lemonade) or keep common Indian names.
- qty: number of servings/pieces (half=0.5, quarter=0.25, a/few=1). For partial chocolate bars or packets (e.g. "3 squares of Dairy Milk" out of a typical 12-square 100g bar), convert to an accurate decimal fraction (e.g. 0.25) and note "3 squares" in notes.
- modifiers: optional per-serving adjustments (sugar_tsp: number or null, ghee_tsp: number, oil_level: less|normal|extra, salt_level: less|normal|extra, portion: small|regular|large, where: home|canteen|restaurant). "spicy" alone changes nothing.
- resisted: foods the user wanted to eat but resisted/avoided.
- user_question: short summary if they asked whether the meal is okay or asked for advice, else null.
Current time: $clock.''';

    final turns = [
      ...history.length > 4 ? history.sublist(history.length - 4) : history,
      ChatTurn('user', text),
    ];
    final r = await _run(
      system: system,
      turns: turns,
      temperature: 0.1,
      maxTokens: 350,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null) return null;

    final isLog = j['is_log'] == true;
    final mealRaw = j['meal']?.toString();
    final meal = {'breakfast', 'lunch', 'snack', 'dinner'}.contains(mealRaw) ? mealRaw : null;
    final eaten = <ExtractedEatenItem>[];
    if (j['eaten'] is List) {
      for (final e in (j['eaten'] as List)) {
        if (e is! Map) continue;
        final name = (e['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final q = (e['qty'] is num) ? (e['qty'] as num).toDouble() : 1.0;
        final mItem = e['meal']?.toString();
        final mods = e['modifiers'] is Map
            ? Map<String, dynamic>.from(e['modifiers'] as Map)
            : null;
        eaten.add(ExtractedEatenItem(
          (e['phrase'] ?? name).toString(),
          name,
          (q > 0 && q <= 30) ? q : 1.0,
          (e['notes'] ?? '').toString().trim(),
          {'breakfast', 'lunch', 'snack', 'dinner'}.contains(mItem) ? mItem : null,
          mods,
        ));
      }
    }
    final resisted = (j['resisted'] is List)
        ? (j['resisted'] as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : <String>[];
    final uq = j['user_question']?.toString().trim();
    return ExtractedMealIntent(
      isLog: isLog,
      meal: meal,
      eaten: eaten,
      resisted: resisted,
      userQuestion: (uq == null || uq.isEmpty || uq == 'null') ? null : uq,
    );
  }

  /// Matches an ambiguous dish against ONLY the Top-K local DB candidates.
  /// Can ask 1 short clarifying question (e.g. gravy vs dry) when [mayAsk] is true.
  Future<CandidateMatchResult?> matchAndAdjustCandidate({
    required String dishQuery,
    required String userDetails,
    required List<String> candidateLines,
    required bool mayAsk,
  }) async {
    if (candidateLines.isEmpty) return null;
    final system = '''
You match a user's dish to the closest entry in a small candidate list from our database and return JSON only:
{"base_id": "ck_...", "multiplier": 1.0, "ask": null}
CANDIDATES (id | name | unit | kcal | protein_g | carbs_g | fat_g):
${candidateLines.join('\n')}

Rules:
- Pick the best matching "base_id" from CANDIDATES.
- "multiplier": between 0.75 and 1.45 to adjust for preparation richness (e.g. spicy/creamy/oily gravy = 1.15-1.25, light/dry/tandoori = 0.9-1.0).
- ${mayAsk ? 'If the user gave NO preparation details and candidates differ significantly (e.g. gravy vs tandoori/dry), set "ask" to ONE short friendly question (under 18 words) to clarify. Otherwise set "ask": null.' : 'Set "ask": null and pick the best base_id and multiplier now.'}''';

    final r = await _run(
      system: system,
      turns: [
        ChatTurn('user', 'Dish: "$dishQuery"\nUser details: "${userDetails.isEmpty ? 'none' : userDetails}"')
      ],
      temperature: 0.15,
      maxTokens: 180,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null) return null;
    final mult = (j['multiplier'] is num) ? (j['multiplier'] as num).toDouble().clamp(0.75, 1.45) : 1.0;
    final ask = j['ask']?.toString().trim();
    return CandidateMatchResult(
      baseId: j['base_id']?.toString().trim(),
      multiplier: mult,
      ask: (ask == null || ask.isEmpty || ask == 'null') ? null : ask,
    );
  }

  /// Option 1: Looks up nutrition for ONE serving of a dish by name.
  /// Returns null if AI is unavailable or fails.
  Future<FoodItem?> lookupDishNutrition({
    required String dishName,
    required String servingUnit,
  }) async {
    const system = '''
You are an Indian & international nutrition database expert. Return ONLY a JSON object for ONE serving of the requested dish:
{
  "kcal": 280,
  "protein": 12.0,
  "carbs": 24.0,
  "fat": 14.0,
  "sat_fat": 4.5,
  "sugar": 3.5,
  "fiber": 4.0,
  "sodium": 420.0,
  "cholesterol": 15.0,
  "iron": 2.1,
  "zinc": 1.6,
  "veg": true,
  "tags": ["whole", "protein"]
}
Allowed tags: whole, protein, fruit, vegetable, pulse, sweet, fried, sugary_drink, alcohol, junk, dairy.
Rules:
- Use realistic Indian home/standard portion values for the given serving unit.
- Never return negative numbers. For vegetarian dishes without dairy/egg/meat, cholesterol is 0.
- Do not tag savory sabjis or plain dairy as "sweet".''';

    final r = await _run(
      system: system,
      turns: [ChatTurn('user', 'Dish: "$dishName"\nServing unit: "$servingUnit"')],
      temperature: 0.15,
      maxTokens: 350,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null) return null;

    double nv(String k, double maxV) {
      final v = j[k];
      return v is num ? v.toDouble().clamp(0.0, maxV).toDouble() : 0.0;
    }

    final kcal = nv('kcal', 2500);
    if (kcal <= 0) return null;
    final tags = (j['tags'] is List)
        ? (j['tags'] as List).map((e) => e.toString()).where(_allowedTags.contains).toList()
        : <String>[];

    return FoodItem(
      id: 'cu_${newId()}',
      sourceType: 'custom',
      category: 'cooked_dish',
      name: dishName.trim(),
      unit: servingUnit.trim().isEmpty ? 'serving' : servingUnit.trim(),
      kcal: kcal.roundToDouble(),
      protein: double.parse(nv('protein', 200).toStringAsFixed(1)),
      carbs: double.parse(nv('carbs', 350).toStringAsFixed(1)),
      fat: double.parse(nv('fat', 200).toStringAsFixed(1)),
      satFat: double.parse(nv('sat_fat', 120).toStringAsFixed(2)),
      sugar: double.parse(nv('sugar', 150).toStringAsFixed(1)),
      fiber: double.parse(nv('fiber', 60).toStringAsFixed(1)),
      sodium: double.parse(nv('sodium', 4000).toStringAsFixed(1)),
      cholesterol: double.parse(nv('cholesterol', 1200).toStringAsFixed(1)),
      iron: double.parse(nv('iron', 40).toStringAsFixed(2)),
      zinc: double.parse(nv('zinc', 40).toStringAsFixed(2)),
      tags: tags,
      veg: j['veg'] != false,
      custom: true,
    );
  }

  /// Option 2A: Parses a natural-language recipe into raw ingredient names & grams
  /// (converting spoons/cups/pieces into approximate grams).
  Future<ParsedRecipe?> parseRecipeIngredients({required String recipeText}) async {
    const system = '''
You parse a homemade recipe description into raw ingredients with weights in grams.
Return ONLY a JSON object:
{
  "servings": 2,
  "unit": "bowl",
  "ingredients": [
    {"name": "paneer", "grams": 200},
    {"name": "tomato", "grams": 150},
    {"name": "ghee", "grams": 14}
  ]
}
Rules:
- Convert household units to grams (1 tbsp oil/ghee = 14g, 1 tsp = 5g, 1 medium onion = 80g, 1 medium tomato = 100g, 1 cup = 150g, 1 egg = 50g).
- Use plain English/Indian ingredient names (e.g. paneer, tomato, onion, mustard oil, moong dal, wheat flour).
- Ignore negligible spices (< 2g like pinch of salt/haldi) unless salt/sugar/oil is significant.
- servings defaults to 1 if not stated; unit defaults to "serving" or "bowl".''';

    final r = await _run(
      system: system,
      turns: [ChatTurn('user', recipeText)],
      temperature: 0.15,
      maxTokens: 450,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null || j['ingredients'] is! List) return null;

    final servings = (j['servings'] is num) ? (j['servings'] as num).toDouble().clamp(0.5, 50.0) : 1.0;
    final unit = (j['unit'] ?? 'serving').toString().trim();
    final list = <RecipeIngredientSpec>[];
    for (final e in (j['ingredients'] as List)) {
      if (e is! Map) continue;
      final name = (e['name'] ?? '').toString().trim();
      final g = (e['grams'] is num) ? (e['grams'] as num).toDouble() : 0.0;
      if (name.isNotEmpty && g > 0 && g <= 5000) {
        list.add(RecipeIngredientSpec(name, g));
      }
    }
    if (list.isEmpty) return null;
    return ParsedRecipe(
      servings: servings,
      unit: unit.isEmpty ? 'serving' : unit,
      ingredients: list,
    );
  }

  /// Option 2B: Estimates nutrition per 100 g for raw ingredients missing from raw_foods.json.
  Future<Map<String, FoodItem>?> estimateRawIngredients(List<String> names) async {
    if (names.isEmpty) return const {};
    const system = '''
Estimate nutrition PER 100 g for each raw ingredient. Return ONLY JSON:
{"items":[{"name":"...","kcal":100,"protein":2.0,"carbs":10.0,"fat":5.0,"sat_fat":1.0,"sugar":2.0,"fiber":1.5,"sodium":10.0,"cholesterol":0.0,"iron":0.5,"zinc":0.3,"veg":true}]}''';

    final r = await _run(
      system: system,
      turns: [ChatTurn('user', 'Ingredients:\n${names.map((n) => '- $n').join('\n')}')],
      temperature: 0.15,
      maxTokens: 500,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    final list = j?['items'];
    if (list is! List) return null;

    final out = <String, FoodItem>{};
    for (final e in list) {
      if (e is! Map) continue;
      final name = (e['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      double nv(String k) => e[k] is num ? (e[k] as num).toDouble().clamp(0.0, 5000.0).toDouble() : 0.0;
      out[name.toLowerCase()] = FoodItem(
        id: 'rw_est_${newId()}',
        sourceType: 'raw',
        category: 'raw_ingredient',
        name: name,
        unit: '100 g',
        gramsPerUnit: 100,
        kcal: nv('kcal'),
        protein: nv('protein'),
        carbs: nv('carbs'),
        fat: nv('fat'),
        satFat: nv('sat_fat'),
        sugar: nv('sugar'),
        fiber: nv('fiber'),
        sodium: nv('sodium'),
        cholesterol: nv('cholesterol'),
        iron: nv('iron'),
        zinc: nv('zinc'),
        veg: e['veg'] != false,
      );
    }
    return out;
  }

  /// Analyzes today's logged foods in chronological order, giving short
  /// per-food advice and highlighting the turning point where the day shifted unhealthy.
  Future<DayTimelineAnalysis?> analyzeDayTimeline({
    required String facts,
    required List<String> chronologicalEntries,
  }) async {
    if (chronologicalEntries.isEmpty) return null;
    final system = '''
You are ArogyaCharya analyzing a user's food timeline for today.
Reply with ONLY a JSON object, no other text:
{
  "summary": "2 concise sentences summarizing how their day went overall.",
  "turning_point_index": 2,
  "turning_point_reason": "1 concise sentence explaining why the day started becoming unhealthy from this food onward (or null if the day stayed healthy).",
  "items": [
    {"index": 0, "status": "good|okay|unhealthy", "advice": "1-2 short sentences of specific advice for this food based on their stats, protein, and health trackers."}
  ]
}
Rules:
- One entry in "items" for EVERY index 0..${chronologicalEntries.length - 1}, in chronological order.
- "turning_point_index": the 0-based index of the FIRST food after which the day's calories, sugar, saturated fat, or food quality clearly shifted unhealthy (or null if none).
- Keep each "advice" direct, honest, and under 28 words.''';

    final r = await _run(
      system: system,
      turns: [
        ChatTurn('user', 'USER FACTS\n$facts\n\nTODAY TIMELINE (chronological)\n${chronologicalEntries.join('\n')}')
      ],
      temperature: 0.25,
      maxTokens: 900,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null || j['items'] is! List) return null;

    final tpIdx = (j['turning_point_index'] is num) ? (j['turning_point_index'] as num).toInt() : null;
    final tpReason = j['turning_point_reason']?.toString().trim();
    final steps = <DayTimelineStep>[];
    for (final e in (j['items'] as List)) {
      if (e is! Map) continue;
      final idx = (e['index'] is num) ? (e['index'] as num).toInt() : steps.length;
      final rawSt = (e['status'] ?? 'okay').toString().toLowerCase();
      final st = {'good', 'okay', 'unhealthy'}.contains(rawSt) ? rawSt : 'okay';
      steps.add(DayTimelineStep(
        index: idx,
        status: st,
        advice: (e['advice'] ?? '').toString().trim(),
        isTurningPoint: tpIdx != null && idx == tpIdx,
      ));
    }
    if (steps.isEmpty) return null;
    return DayTimelineAnalysis(
      summary: (j['summary'] ?? '').toString().trim(),
      turningPointIndex: tpIdx,
      turningPointReason: (tpReason == null || tpReason.isEmpty || tpReason == 'null') ? null : tpReason,
      steps: steps,
    );
  }

  /// Incremental timeline update: analyzes ONLY newly added food entries
  /// without re-evaluating earlier meals.
  Future<DayTimelineAnalysis?> extendDayTimeline({
    required String facts,
    required DayTimelineAnalysis previous,
    required List<String> newEntries,
  }) async {
    if (newEntries.isEmpty) return previous;
    final startIdx = previous.steps.length;
    final system = '''
You are ArogyaCharya updating a user's food timeline with ONLY the newly logged food(s).
Do NOT re-analyze earlier items; only analyze the NEW items starting at index $startIdx.
Reply with ONLY a JSON object:
{
  "summary": "Updated 2-sentence overall summary including the new food(s).",
  "turning_point_index": ${previous.turningPointIndex ?? 'null'},
  "turning_point_reason": ${previous.turningPointReason == null ? 'null' : '"..."'},
  "new_items": [
    {"index": $startIdx, "status": "good|okay|unhealthy", "advice": "1-2 short sentences on how this new food affects their day."}
  ]
}
Rules:
- Keep existing turning_point_index if already set earlier, unless none was set and one of the new items caused the shift.
- One entry in "new_items" for each new food, in order.''';

    final r = await _run(
      system: system,
      turns: [
        ChatTurn(
          'user',
          'USER FACTS\n$facts\n\nPREVIOUS SUMMARY\n${previous.summary}\n'
          'Previous turning point: ${previous.turningPointIndex ?? 'none'} (${previous.turningPointReason ?? ''})\n\n'
          'NEW FOOD(S) TO ANALYZE\n${newEntries.join('\n')}',
        )
      ],
      temperature: 0.25,
      maxTokens: 500,
    );
    if (r == null) return null;
    final j = PlanBuilder.extractJson(r.text);
    if (j == null || j['new_items'] is! List) return null;

    final tpIdx = (j['turning_point_index'] is num)
        ? (j['turning_point_index'] as num).toInt()
        : previous.turningPointIndex;
    final tpReasonRaw = j['turning_point_reason']?.toString().trim();
    final tpReason = (tpReasonRaw == null || tpReasonRaw.isEmpty || tpReasonRaw == 'null')
        ? previous.turningPointReason
        : tpReasonRaw;

    final merged = previous.steps
        .map((s) => DayTimelineStep(
              index: s.index,
              status: s.status,
              advice: s.advice,
              isTurningPoint: tpIdx != null && s.index == tpIdx,
            ))
        .toList();

    for (final e in (j['new_items'] as List)) {
      if (e is! Map) continue;
      final idx = (e['index'] is num) ? (e['index'] as num).toInt() : merged.length;
      final rawSt = (e['status'] ?? 'okay').toString().toLowerCase();
      final st = {'good', 'okay', 'unhealthy'}.contains(rawSt) ? rawSt : 'okay';
      merged.add(DayTimelineStep(
        index: idx,
        status: st,
        advice: (e['advice'] ?? '').toString().trim(),
        isTurningPoint: tpIdx != null && idx == tpIdx,
      ));
    }

    return DayTimelineAnalysis(
      summary: (j['summary'] ?? previous.summary).toString().trim(),
      turningPointIndex: tpIdx,
      turningPointReason: tpReason,
      steps: merged,
    );
  }
}
