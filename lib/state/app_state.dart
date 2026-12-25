import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../config/food_modifiers_config.dart';
import '../core/dates.dart';
import '../core/text_utils.dart';
import '../data/app_database.dart';
import '../data/csv_loader.dart';
import '../logic/activity_calc.dart';
import '../logic/condition_trackers.dart';
import '../logic/day_scorer.dart';
import '../logic/energy_balance.dart';
import '../logic/food_modifier_calc.dart';
import '../logic/home_exercises.dart';
import '../logic/food_quality.dart';
import '../logic/formula_facts.dart';
import '../logic/food_risk.dart';
import '../logic/food_search.dart';
import '../logic/food_tagger.dart';
import '../logic/meal_parser.dart';
import '../logic/intent_parser.dart';
import '../logic/nutrition_calc.dart';
import '../logic/plan_params.dart';
import '../logic/rules_engine.dart';
import '../logic/swap_finder.dart';
import '../models/app_settings.dart';
import '../models/day_verdict.dart';
import '../models/food_item.dart';
import '../models/log_entry.dart';
import '../models/misc.dart';
import '../models/promise.dart';
import '../models/user_profile.dart';
import '../services/ai_providers.dart';
import '../services/coach_service.dart';
import '../services/health_service.dart';
import '../services/notification_service.dart';
import '../services/offline_coach.dart';

/// What the UI needs after the user sends a message from the dashboard.
class InputResult {
  final String reply;
  final String source; // gemini | groq | openrouter | custom | offline | app
  final List<String> unmatched; // items not found in the food list
  final bool logged;
  const InputResult(this.reply, this.source, {this.unmatched = const [], this.logged = false});
}

class _Pick {
  final FoodItem food;
  final double qty;
  final String query;
  final double unc; // uncertainty of the calories (fraction)
  final bool estimated; // calories were estimated by the AI
  final String? meal; // its own meal when the message mixed several times of day
  final FoodModifiers? modifiers;
  const _Pick(this.food, this.qty, this.query, {this.unc = 0.10, this.estimated = false, this.meal, this.modifiers});
}

/// A food the app could not find in its list; waiting for the user's calories.
class _Unknown {
  final String name;
  final double qty;
  final String? variant; // "without sugar" ...
  final String? meal;
  const _Unknown(this.name, this.qty, {this.variant, this.meal});
  String get display => variant == null ? name : '$name ($variant)';
}

/// The short back-and-forth for foods that are not in the list:
/// 1) ask the calories, 2) ask if it should be saved to the food list.
class _Pending {
  String stage = 'kcal'; // clarify | kcal | missing_food | pick_option
  final List<_Unknown> queue;
  final String meal;
  String orig = ''; // the original sentence, while a clarifying question is open
  List<FoodItem> options = const [];
  double optionQty = 1;
  String optionQuery = '';
  String? optionMeal;
  _Pending(this.queue, this.meal);
}

/// Holds everything the screens show, and every action the user can take.
class AppState extends ChangeNotifier {
  AppState({
    required this.db,
    required this.prefs,
    required this.health,
    required this.notifier,
  });

  final AppDatabase db;
  final SharedPreferences prefs;
  final HealthService health;
  final NotificationService notifier;

  // ------------------------------------------------------------------ data
  bool ready = false;
  bool busy = false; // an AI call is running
  bool planBusy = false;
  bool stepsAllowed = false;

  UserProfile? profile;
  Targets? targets;
  PlanParams plan = PlanBuilder.neutral;
  AppSettings settings = const AppSettings();
  String notes = '';

  DateTime now = DateTime.now();
  List<LogEntry> todayLogs = [];
  List<ExerciseEntry> todayExercises = [];
  StepDay? todaySteps;
  List<Promise> promises = [];
  List<ChatMessage> chat = [];
  List<DayVerdict> verdicts = [];
  List<WeightEntry> weights = [];
  List<DaySummary> history = [];
  Map<String, DayTotals> _pastDayTotals = {};
  bool? _pastDayTotalsSynced;
  bool _loadingPastDayTotals = false;

  List<FoodItem> _bundled = [];
  List<FoodItem> customFoods = [];
  FoodSearch foodSearch = const FoodSearch([]);
  SwapFinder swapFinder = const SwapFinder([]);
  late CoachService coach;
  String _playbook = '';
  String? _lastCravingPromiseId;
  _Pending? _pending;
  String? pendingQuestion; // non-null while the app waits for an answer
  double _fillProtein = 0; // protein typed in the "Fill calories" dialog

  String? get pendingStage => _pending?.stage;
  String get pendingFoodName =>
      (_pending != null && _pending!.queue.isNotEmpty) ? _pending!.queue.first.display : '';
  bool get canEstimate => coach.hasAi;

  /// "Fill calories" dialog result: calories (and optional protein) of ONE serving.
  Future<InputResult> fillPending(double kcal, double protein) {
    _fillProtein = protein < 0 ? 0 : protein;
    final k = kcal == kcal.roundToDouble() ? kcal.round().toString() : kcal.toStringAsFixed(1);
    return processMessage('$k kcal');
  }
  Timer? _midnight;
  Timer? _tipTimer;
  String tipText = ''; // the newest personal tip
  DateTime? tipDay; // the day that tip was made for
  bool _tipBusy = false;
  String _weekFoodFacts = ''; // food of the previous days, for the chat advisor
  Map<String, String> _ratings = {}; // 'foodId|goal|notesHash' -> 'tier|why'
  double _burnCal = 1.0; // personal correction of the resting burn, from weigh-ins
  Set<String> trackedMeters = {}; // user-selected health condition meter IDs
  // foodId -> { 'lastSig': String, 'count': int, 'default': Map<String, dynamic>? }
  Map<String, Map<String, dynamic>> _modDefaults = {};
  // normalized phrase -> cached AI parse JSON
  Map<String, Map<String, dynamic>> _phraseCache = {};

  // ---------------------------------------------------------------- startup
  Future<List<FoodItem>> _loadAssetFoodsV2(String path) async {
    final raw = await rootBundle.loadString(path);
    return V2FoodCsvLoader.parseCsv(raw);
  }

  List<FoodItem> get rawFoods =>
      _bundled.where((f) => f.sourceType == 'raw').toList();

  FoodItem? get gheeFood => _foodById(FoodModifiersConfig.gheeFoodId);

  Future<void> init() async {
    await db.open();
    _bundled = await _loadAssetFoodsV2('assets/aarogya_foods_v2_per100g.csv');
    try {
      final md = await db.getKv('food_modifier_defaults_v1');
      if (md != null) {
        final decoded = jsonDecode(md) as Map<String, dynamic>;
        _modDefaults = decoded.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
      }
      final pc = await db.getKv('phrase_modifier_cache_v1');
      if (pc != null) {
        final decoded = jsonDecode(pc) as Map<String, dynamic>;
        _phraseCache = decoded.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
      }
    } catch (_) {}
    swapFinder = SwapFinder.fromJsonString(await rootBundle.loadString('assets/swaps.json'));
    _playbook = await rootBundle.loadString('assets/coach_playbook.md');
    coach = CoachService(playbook: _playbook, settings: AiSettings.fromPrefs(prefs));
    customFoods = await db.customFoods();
    _rebuildFoodIndex();

    profile = await db.getProfile();
    final sj = await db.getKv('settings');
    if (sj != null) settings = AppSettings.fromJson(jsonDecode(sj) as Map<String, dynamic>);
    notes = await db.getKv('notes') ?? '';
    if (profile != null) {
      targets = NutritionCalc.targets(profile!);
      try {
        final sp = await db.getKv('scientific_plan');
        if (sp != null) {
          final j = jsonDecode(sp) as Map<String, dynamic>;
          targets = Targets(
            bmr: targets!.bmr,
            tdee: targets!.tdee,
            calories: (j['calories'] as num).toDouble(),
            protein: (j['protein'] as num).toDouble(),
            carbs: (j['carbs'] as num).toDouble(),
            fat: (j['fat'] as num).toDouble(),
            sugarMax: (j['sugarMax'] as num?)?.toDouble() ?? targets!.sugarMax,
            dailyDeficit: targets!.tdee - (j['calories'] as num).toDouble(),
            clamped: targets!.clamped,
            note: (j['rationale'] ?? targets!.note).toString(),
          );
        }
      } catch (_) {}
      final pj = await db.getKv('plan');
      plan = pj != null
          ? PlanParams.fromJson(jsonDecode(pj) as Map<String, dynamic>)
          : PlanBuilder.defaults(profile!, stepGoal: settings.stepTarget);
    }
    chat = await db.recentChat();
    try {
      final tj = await db.getKv('tip');
      if (tj != null) {
        final j = jsonDecode(tj) as Map<String, dynamic>;
        tipText = (j['text'] ?? '').toString();
        tipDay = j['day'] == null ? null : parseDayKey(j['day'] as String);
      }
    } catch (_) {}
    weights = await db.allWeights();
    verdicts = await db.allVerdicts();
    try {
      final rj = await db.getKv('food_ratings');
      if (rj != null) {
        _ratings = (jsonDecode(rj) as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    try {
      final tm = await db.getKv('tracked_meters');
      if (tm != null) {
        trackedMeters = (jsonDecode(tm) as List).map((e) => e.toString()).toSet();
      }
    } catch (_) {}
    _recalibrate();

    if (prefs.getBool('health_on') == true) {
      stepsAllowed = await health.connect();
    }
    await refresh();
    ready = true;
    notifyListeners();

    if (profile != null) {
      unawaited(_afterStart());
    }
  }

  Future<void> _afterStart() async {
    await onResume();
    _armMidnight();
  }

  void _armMidnight() {
    _midnight?.cancel();
    final next = addDays(dayStart(DateTime.now()), 1).add(const Duration(seconds: 15));
    _midnight = Timer(next.difference(DateTime.now()), () async {
      await onResume();
      _armMidnight();
    });
  }

  /// Runs when the app opens, comes to the foreground, or the clock passes
  /// midnight: syncs steps, scores any finished days, refreshes reminders.
  Future<void> onResume() async {
    if (!ready || profile == null) return;
    await syncSteps(days: 2);
    await finalizePastDays();
    await refresh();
    await rescheduleReminders();
    unawaited(ensureTip());
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _tipTimer?.cancel();
    super.dispose();
  }

  bool get tipIsToday => tipDay != null && sameDay(tipDay!, DateTime.now());

  /// One tip a day. Tries after midnight (and whenever the app opens); when the
  /// AI is busy it waits one hour before the next try; once a tip exists for
  /// today it stops. Until then the previous tip stays on screen.
  Future<void> ensureTip() async {
    if (profile == null || !coach.hasAi || _tipBusy) return;
    if (tipIsToday) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lastTry = int.tryParse(await db.getKv('tip_try') ?? '');
    if (lastTry != null && nowMs - lastTry < 3600 * 1000) {
      _armTipTimer(Duration(milliseconds: 3600 * 1000 - (nowMs - lastTry) + 1000));
      return;
    }
    final logged = history.where((d) => d.logCount > 0).take(5).toList();
    if (logged.length < 2) return; // not enough food records to base a tip on
    _tipBusy = true;
    await db.setKv('tip_try', nowMs.toString());
    String? text;
    try {
      final days = history.take(5).map((d) =>
          '${fmtWeekday(d.day)}: ${d.logCount == 0 ? 'nothing logged' : '${d.kcal.round()} kcal, protein ${d.protein.round()} g, ${d.steps} steps'}');
      List<String> earlier = [];
      try {
        final hj = await db.getKv('tip_hist');
        if (hj != null) earlier = (jsonDecode(hj) as List).map((e) => e.toString()).toList();
      } catch (_) {}
      final data = StringBuffer()
        ..writeln(_goalFacts())
        ..writeln('Last days: ${days.join(' | ')}')
        ..writeln('Foods eaten: $_weekFoodFacts');
      if (notes.trim().isNotEmpty) data.writeln('Personal notes: ${notes.trim()}');
      if (earlier.isNotEmpty) data.writeln('Earlier tips (do not repeat): ${earlier.join(' || ')}');
      text = await coach.dailyTip(data: data.toString());
      if (text != null) {
        tipText = text;
        tipDay = dayStart(DateTime.now());
        await db.setKv('tip', jsonEncode({'day': dayKey(tipDay!), 'text': text}));
        earlier = [...earlier, text];
        if (earlier.length > 4) earlier = earlier.sublist(earlier.length - 4);
        await db.setKv('tip_hist', jsonEncode(earlier));
      }
    } catch (_) {}
    _tipBusy = false;
    if (text == null) _armTipTimer(const Duration(hours: 1));
    notifyListeners();
  }

  void _armTipTimer(Duration d) {
    _tipTimer?.cancel();
    _tipTimer = Timer(d, () => ensureTip());
  }

  Map<String, int> _foodFreq = {};

  Future<void> _refreshFoodFrequency() async {
    final from = addDays(dayStart(now), -30);
    final to = addDays(dayStart(now), 1);
    final logs = await db.logsBetween(from, to);
    final freq = <String, int>{};
    for (final l in logs) {
      if (l.parts.isNotEmpty) {
        for (final pt in l.parts) {
          if (pt.foodId != null) freq[pt.foodId!] = (freq[pt.foodId!] ?? 0) + 1;
        }
      } else if (l.foodId != null) {
        freq[l.foodId!] = (freq[l.foodId!] ?? 0) + 1;
      }
    }
    _foodFreq = freq;
  }

  void _rebuildFoodIndex() {
    foodSearch = FoodSearch([...customFoods, ..._bundled], frequency: _foodFreq);
  }

  // ------------------------------------------------------------ derived data
  bool get hasProfile => profile != null;
  double get calTarget => targets?.calories ?? 2000;
  double get proteinTarget => targets?.protein ?? 60;

  DayTotals get totals => DayTotals.from(todayLogs);
  int get steps => todaySteps?.steps ?? 0;
  double get stepKm {
    final s = todaySteps;
    if (s == null) return 0;
    if (s.distanceKm > 0) return s.distanceKm;
    return profile == null ? 0 : ActivityCalc.distanceKmFromSteps(s.steps, profile!.heightCm);
  }

  double get stepsBurned => profile == null
      ? 0
      : ActivityCalc.stepsKcal(
          steps: steps,
          distanceKm: todaySteps?.distanceKm ?? 0,
          weightKg: profile!.weightKg,
          heightCm: profile!.heightCm);
  double get exerciseBurned => todayExercises.fold(0.0, (s, e) => s + e.kcal);
  double get burned => stepsBurned + exerciseBurned;
  double get netKcal => totals.kcal - burned;
  double get budget => calTarget + AppConfig.exerciseCredit * exerciseBurned;
  double get remaining => budget - totals.kcal;
  EnergyReport get todayReport => profile == null
      ? EnergyReport.empty
      : EnergyBalance.compute(
          profile: profile!,
          logs: todayLogs,
          steps: steps,
          distanceKm: todaySteps?.distanceKm ?? 0,
          exercises: todayExercises,
          burnCalibration: _burnCal);

  /// Calories above today's plan if the day ended now (full-day burn counted).
  double get overPlanKcal =>
      profile == null || todayLogs.isEmpty ? 0 : EnergyBalance.overPlanKcal(todayReport, profile!);

  /// Home-exercise advice after a heavy day. Empty when not needed.
  String compensationText() {
    if (profile == null || todayLogs.isEmpty) return '';
    final over = overPlanKcal;
    if (over < 150) return '';
    final b = StringBuffer(
        'You are about ${over.round()} kcal above your plan for today. Burn it off at home, no gym needed. ');
    b.write(HomeExercises.suggestText(over > 600 ? 600 : over, profile!.weightKg));
    if (over > 600) {
      b.write(' That is the most I will ask in one day. Spread the rest over the next two days and eat lighter.');
    }
    b.write(' Tell me when you do it, for example "I did 20 push-ups", and I will count it.');
    return b.toString();
  }

  /// Yesterday's stored report, or null when there is none.
  DayVerdict? get yesterdayReport {
    final y = addDays(dayStart(now), -1);
    for (final v in verdicts) {
      if (sameDay(v.day, y)) return v;
    }
    return null;
  }

  /// Finished days with a report, newest first.
  List<DayVerdict> recentReports([int n = 30]) {
    final l = verdicts.where((v) => v.hasReport).toList()..sort((a, b) => b.day.compareTo(a.day));
    return l.length <= n ? l : l.sublist(0, n);
  }

  void _recalibrate() {
    final m = <String, double>{};
    for (final v in verdicts) {
      if (v.hasReport) m[dayKey(v.day)] = v.netKcal;
    }
    _burnCal = EnergyBalance.calibration(weights: weights, netByDay: m, today: dayStart(now));
  }

  int get breaksToday => promises.fold(0, (s, p) => s + p.breaksOn(now));

  DayScore get liveScore => DayScorer.score(
        DayInput(totals: totals, steps: steps, promiseBreaks: breaksToday),
        plan,
        calTarget: calTarget,
        proteinTarget: proteinTarget,
      );

  List<ConditionGroupSummary> get activeConditionGroups =>
      profile == null ? const [] : ConditionTrackers.selectedGroups(trackedMeters, profile!, totals, targets);

  List<ConditionMeter> get activeConditionMeters =>
      profile == null ? const [] : ConditionTrackers.flatMeters(trackedMeters, profile!, totals, targets);

  Future<void> setTrackedMeters(Set<String> ids) async {
    trackedMeters = Set<String>.from(ids);
    await db.setKv('tracked_meters', jsonEncode(trackedMeters.toList()));
    notifyListeners();
  }

  DayContext get dayContext => DayContext(
        now: now,
        kcalEaten: totals.kcal,
        kcalTarget: calTarget,
        exerciseKcal: exerciseBurned,
        exerciseCredit: AppConfig.exerciseCredit,
        protein: totals.protein,
        proteinTarget: proteinTarget,
        steps: steps,
        stepsKnown: stepsAllowed || todaySteps != null,
        stepTarget: plan.stepGoal,
        todayLogs: todayLogs,
        history: history,
        promises: promises,
        lateHour: settings.lateHour,
        conditionMeters: activeConditionMeters,
      );

  List<Alert> get alerts => profile == null ? const [] : RulesEngine.evaluate(dayContext);

  /// Active promises that have been broken at least once, newest break first.
  List<Promise> get brokenPromises {
    final l = promises.where((p) => p.isInEffect(now) && p.breakCount > 0).toList();
    l.sort((a, b) => b.lastBreak!.compareTo(a.lastBreak!));
    return l;
  }

  List<Promise> get activePromises => promises.where((p) => p.isInEffect(now)).toList();

  ChatMessage? get lastCoachMessage {
    for (var i = chat.length - 1; i >= 0; i--) {
      if (!chat[i].isUser) return chat[i];
    }
    return null;
  }

  List<DayVerdict> get lastVerdicts =>
      verdicts.length <= 7 ? verdicts : verdicts.sublist(verdicts.length - 7);

  int get healthyDays => healthyDayStats.healthy;
  int get unfitDays => verdicts.where((v) => v.unfit).length;

  /// Logged days where calories <= planned target AND all active upper-limit
  /// Health Condition Trackers stayed within their control range.
  ({int healthy, int logged}) get healthyDayStats {
    if (_pastDayTotalsSynced != true && !_loadingPastDayTotals) {
      _loadingPastDayTotals = true;
      Future.microtask(() async {
        try {
          await _loadPastDayTotals();
        } finally {
          _loadingPastDayTotals = false;
        }
        notifyListeners();
      });
    }
    final vTargets = <String, double>{
      for (final v in verdicts)
        if (v.target > 0) dayKey(v.day): v.target,
    };
    bool isDayHealthy(DayTotals dt, double targetKcal) {
      if (dt.kcal.round() > targetKcal.round()) return false;
      if (profile == null) return true;
      final meters = ConditionTrackers.flatMeters(trackedMeters, profile!, dt, targets);
      return !meters.any((m) => m.exceeded);
    }

    var logged = 0;
    var healthy = 0;
    for (final e in _pastDayTotals.entries) {
      logged++;
      final dayTarget = vTargets[e.key] ?? calTarget;
      if (isDayHealthy(e.value, dayTarget)) healthy++;
    }
    if (todayLogs.isNotEmpty) {
      logged++;
      if (isDayHealthy(totals, calTarget)) healthy++;
    }
    return (healthy: healthy, logged: logged);
  }

  /// Consecutive healthy days ending at the most recent scored day.
  int get healthyStreak {
    var n = 0;
    for (var i = verdicts.length - 1; i >= 0; i--) {
      if (verdicts[i].healthy) {
        n++;
      } else {
        break;
      }
    }
    return n;
  }

  AiSettings get aiSettings => AiSettings.fromPrefs(prefs);

  // --------------------------------------------------------------- loading
  Future<void> _loadToday() async {
    final t0 = dayStart(now);
    final t1 = addDays(t0, 1);
    todayLogs = await db.logsBetween(t0, t1);
    todayExercises = await db.exercisesBetween(t0, t1);
    final s = await db.stepsBetween(t0, t0);
    todaySteps = s.isEmpty ? null : s.first;
    promises = await db.allPromises();
  }

  Future<void> _buildHistory() async {
    final today = dayStart(now);
    final from = addDays(today, -7);
    final logs = await db.logsBetween(from, today);
    final stepRows = await db.stepsBetween(from, addDays(today, -1));
    final out = <DaySummary>[];
    for (var i = 1; i <= 7; i++) {
      final d = addDays(today, -i);
      final dl = logs.where((l) => sameDay(l.time, d)).toList();
      final t = DayTotals.from(dl);
      final st = stepRows.where((s) => sameDay(s.day, d)).toList();
      out.add(DaySummary(
        day: d,
        kcal: t.kcal,
        protein: t.protein,
        steps: st.isEmpty ? 0 : st.first.steps,
        logCount: dl.length,
        lateCount: dl.where((l) => isLateNight(l.time, settings.lateHour)).length,
      ));
    }
    history = out;
    final lines = <String>[];
    for (var i = 1; i <= 7; i++) {
      final d = addDays(today, -i);
      final dl = logs.where((l) => sameDay(l.time, d)).toList();
      if (dl.isEmpty) continue;
      final kc = dl.fold<double>(0, (a, l) => a + l.kcal);
      lines.add('${fmtWeekday(d)}: ${dl.map((l) => l.name).join(', ')} (${kc.round()} kcal)');
    }
    final joined = lines.join(' | ');
    _weekFoodFacts = joined.length > 1400 ? joined.substring(0, 1400) : joined;
  }

  Future<void> _loadPastDayTotals() async {
    final today = dayStart(now);
    final pastLogs = await db.logsBetween(DateTime(2000), today);
    final byDay = <String, List<LogEntry>>{};
    for (final l in pastLogs) {
      final k = dayKey(l.time);
      (byDay[k] ??= []).add(l);
    }
    _pastDayTotals = {
      for (final e in byDay.entries) e.key: DayTotals.from(e.value),
    };
    _pastDayTotalsSynced = true;

    final vTargets = <String, double>{
      for (final v in verdicts)
        if (v.target > 0) dayKey(v.day): v.target,
    };
    final keys = _pastDayTotals.keys.toList()..sort();
    debugPrint('=== [DB LOGGED DAYS] past=${keys.length} days (${pastLogs.length} entries), today=${todayLogs.length} entries ===');
    for (final k in keys) {
      final dt = _pastDayTotals[k]!;
      final dayTarget = vTargets[k] ?? calTarget;
      final meters = profile == null
          ? const <ConditionMeter>[]
          : ConditionTrackers.flatMeters(trackedMeters, profile!, dt, targets);
      final exceeded = meters
          .where((m) => m.exceeded)
          .map((m) => '${m.condition}:${m.label} ${fmtNum(m.current, 1)}/${fmtNum(m.target, 0)}${m.unit}')
          .toList();
      final okCal = dt.kcal.round() <= dayTarget.round();
      final status = (okCal && exceeded.isEmpty) ? 'HEALTHY' : 'UNHEALTHY';
      debugPrint(
        '  $k | items=${byDay[k]!.length} | kcal=${dt.kcal.round()}/${dayTarget.round()} | '
        'limits=${exceeded.isEmpty ? 'OK' : exceeded.join(', ')} => $status',
      );
    }
    if (todayLogs.isNotEmpty) {
      final meters = profile == null
          ? const <ConditionMeter>[]
          : ConditionTrackers.flatMeters(trackedMeters, profile!, totals, targets);
      final exceeded = meters
          .where((m) => m.exceeded)
          .map((m) => '${m.condition}:${m.label} ${fmtNum(m.current, 1)}/${fmtNum(m.target, 0)}${m.unit}')
          .toList();
      final okCal = totals.kcal.round() <= calTarget.round();
      final status = (okCal && exceeded.isEmpty) ? 'HEALTHY' : 'UNHEALTHY';
      debugPrint(
        '  ${dayKey(now)} (TODAY) | items=${todayLogs.length} | kcal=${totals.kcal.round()}/${calTarget.round()} | '
        'limits=${exceeded.isEmpty ? 'OK' : exceeded.join(', ')} => $status',
      );
    }
    final totalLogged = keys.length + (todayLogs.isNotEmpty ? 1 : 0);
    debugPrint('=== [DB LOGGED DAYS TOTAL] $totalLogged logged days ===');
  }

  Future<void> refresh() async {
    now = DateTime.now();
    await _loadToday();
    await _refreshFoodFrequency();
    _rebuildFoodIndex();
    await _completeExpiredPromises();
    await _buildHistory();
    await _loadPastDayTotals();
    notifyListeners();
  }

  Future<void> _completeExpiredPromises() async {
    for (var i = 0; i < promises.length; i++) {
      final p = promises[i];
      if (p.isActive && p.isExpired(now)) {
        final done = p.copyWith(status: 'completed');
        promises[i] = done;
        await db.upsertPromise(done);
        await _say(
            'Promise complete: no ${p.food} for ${p.durationDays} days, with ${p.breakCount} break(s) and ${p.resistCount} cravings resisted. That is real discipline.',
            'app');
      }
    }
  }

  // ----------------------------------------------------------------- chat
  Future<void> _say(String text, String source) async {
    final m = ChatMessage(
        id: newId(), time: DateTime.now(), role: 'coach', text: text, source: source);
    chat.add(m);
    if (chat.length > 300) chat = chat.sublist(chat.length - 300);
    await db.insertChat(m);
  }

  Future<void> _userSays(String text) async {
    final m = ChatMessage(id: newId(), time: DateTime.now(), role: 'user', text: text);
    chat.add(m);
    await db.insertChat(m);
  }

  List<ChatTurn> _turns(int limit) {
    final l = chat.length <= limit ? chat : chat.sublist(chat.length - limit);
    return l.map((m) => ChatTurn(m.isUser ? 'user' : 'assistant', m.text)).toList();
  }

  Future<void> clearChat() async {
    await db.clearChat();
    chat = [];
    notifyListeners();
  }

  // ---------------------------------------------------------------- facts
  String _swapFacts(List<SwapOption> swaps) => swaps.isEmpty
      ? ''
      : 'SWAP OPTIONS: ${swaps.map((s) => '${s.name} (~${s.kcal} kcal)').join(', ')}';

  String _goalFacts() {
    final p = profile!;
    final t = targets!;
    return 'Goal: ${p.goal}. Current weight ${fmtNum(p.weightKg, 1)} kg, target ${fmtNum(p.targetWeightKg, 1)} kg, '
        'planned change about ${fmtNum(p.monthlyChangeKg, 1)} kg in 30 days (${fmtNum(p.weeklyRateKg, 2)} kg/week). '
        'Age ${p.age}, sex ${p.sex}, height ${fmtNum(p.heightCm, 0)} cm, activity ${p.activity}, '
        'vegetarian ${p.vegetarian}. Daily calorie target ${t.calories.round()} kcal, protein target ${t.protein.round()} g, '
        'maintenance ${t.tdee.round()} kcal. Step goal ${settings.stepTarget}.';
  }

  String _logFact(LogEntry e) {
    final inner = e.parts.length > 1
        ? e.parts.map((p) => '${p.qty == 1 ? '' : '${fmtNum(p.qty)}x '}${p.name} ${p.kcal.round()}').join(', ')
        : e.name;
    return '${e.meal}: $inner = ${e.kcal.round()} kcal${e.estimated ? ' (estimated)' : ''}';
  }

  String _facts({List<SwapOption> swaps = const []}) {
    final p = profile!;
    final t = targets!;
    final tot = totals;
    final rep = todayReport;
    final goalWords = p.goal == 'lose'
        ? 'lose about ${fmtNum(p.monthlyChangeKg.abs(), 1)} kg in 30 days'
        : (p.goal == 'gain' ? 'gain about ${fmtNum(p.monthlyChangeKg.abs(), 1)} kg in 30 days' : 'maintain their weight');
    coach.identity = '${p.name.trim().isEmpty ? 'the user' : p.name.trim()}, whose goal is to $goalWords';
    final b = StringBuffer();
    b.writeln('Name: ${p.name}');
    b.writeln(_goalFacts());
    if (p.why.trim().isNotEmpty) b.writeln('Why they started (their words): "${p.why.trim()}"');
    if (p.weakMoments.trim().isNotEmpty) b.writeln('Weak moments: ${p.weakMoments.trim()}');
    b.writeln('Time now: ${fmtTime(now)}');
    b.writeln(
        'Today: eaten ${tot.kcal.round()} of ${t.calories.round()} kcal, remaining ${remaining.round()} kcal. '
        'Good ${tot.good.round()}, okay ${tot.ok.round()}, bad ${tot.bad.round()} kcal. '
        'Protein ${tot.protein.round()} of ${t.protein.round()} g.');
    b.writeln(
        'Steps ${steps} of ${plan.stepGoal}, about ${stepsBurned.round()} kcal burned from steps.');
    if (rep.hasData) {
      b.writeln(
          'Energy today: ate ${rep.intake.round()} kcal, burn so far counted at ${rep.burn.round()} kcal for the whole day '
          '(resting+daily movement ${rep.base.round()}, extra walking ${rep.stepsKcal.round()}, exercise ${rep.exerciseKcal.round()}). '
          'If the day ended now: ${rep.headline(past: false)} (estimate). ${EnergyBalance.paceLine(rep, p)}');
    }
    if (todayLogs.isNotEmpty) {
      b.writeln('Eaten today: ${todayLogs.map(_logFact).join('; ')}.');
    }
    if (todayExercises.isNotEmpty) {
      b.writeln('Exercise today: ${todayExercises.map((e) => '${e.name} (about ${e.kcal.round()} kcal)').join(', ')}.');
    }
    if (_weekFoodFacts.isNotEmpty) b.writeln('Food in the previous days: $_weekFoodFacts');
    if (weights.isNotEmpty) {
      final w = weights.length <= 4 ? weights : weights.sublist(weights.length - 4);
      b.writeln('Recent weigh-ins: ${w.map((x) => '${fmtDate(x.day)} ${fmtNum(x.kg, 1)} kg').join(', ')}.');
    }
    final ap = activePromises;
    if (ap.isNotEmpty) {
      b.writeln('Active promises:');
      for (final pr in ap) {
        b.writeln(
            '- No ${pr.food}: day ${pr.dayNumber(now)} of ${pr.durationDays}, ${pr.daysLeft(now)} days left, '
            'break count ${pr.breakCount}, cravings resisted ${pr.resistCount}'
            '${pr.reason.trim().isEmpty ? '' : ', their reason: "${pr.reason.trim()}"'}.');
      }
    }
    final al = alerts;
    if (al.isNotEmpty) b.writeln('Alerts: ${al.take(3).map((a) => a.title).join('; ')}.');
    final cg = activeConditionGroups;
    if (cg.isNotEmpty) {
      b.writeln('Health condition trackers:');
      for (final g in cg) {
        final parts = g.meters.map((m) {
          final cur = m.unit == 'mg' ? m.current.round().toString() : m.current.toStringAsFixed(1);
          final tgt = m.target.round().toString();
          final flag = m.exceeded ? ' OVER' : (m.nearLimit ? ' NEAR_LIMIT' : '');
          return '${m.label} $cur/$tgt ${m.unit}${m.isUpperLimit ? ' max' : ''}$flag';
        }).join(', ');
        b.writeln('- ${g.title}: $parts');
      }
    }
    final lv = recentReports(5);
    if (lv.isNotEmpty) {
      b.writeln(
          'Recent days (estimated fat change): ${lv.map((v) => '${fmtDate(v.day)} ${v.rangeText}').join(', ')}.');
    }
    if (notes.trim().isNotEmpty) {
      final n = notes.trim();
      b.writeln('Personal and health notes they asked to be remembered (use them when judging food for them): ${n.length > 800 ? n.substring(n.length - 800) : n}');
    }
    final sw = _swapFacts(swaps);
    if (sw.isNotEmpty) b.writeln(sw);
    return b.toString();
  }

  // ------------------------------------------------------- profile and plan
  Future<void> saveProfile(UserProfile p, {bool first = false}) async {
    profile = p;
    await db.saveProfile(p);
    targets = NutritionCalc.targets(p);
    if (first) {
      await db.setKv('start_day', dayKey(DateTime.now()));
    }
    final today = dayStart(DateTime.now());
    await db.upsertWeight(WeightEntry(day: today, kg: p.weightKg));
    weights = await db.allWeights();
    plan = PlanBuilder.defaults(p, stepGoal: settings.stepTarget);
    await db.setKv('plan', jsonEncode(plan.toJson()));
    await refresh();
    unawaited(regeneratePlan());
    if (first) {
      await _afterFirstSetup();
    } else {
      await rescheduleReminders();
    }
  }

  // ------------------------------------------------ AI scientific onboarding
  /// Step 1: Analyze daily schedule via AI (no offline fallback).
  /// Stores schedule summary + estimated maintenance kcal in SQLite when complete.
  Future<ScheduleAnalysis?> analyzeOnboardingSchedule({
    required List<ChatTurn> dialogue,
    required double weightKg,
    required double heightCm,
    required int age,
    required String sex,
    bool forceComplete = false,
  }) async {
    if (!coach.hasAi) return null;
    final bmr = 10 * weightKg + 6.25 * heightCm - 5 * age + (sex == 'male' ? 5 : -161);
    final res = await coach.analyzeDailySchedule(
      dialogue: dialogue,
      weightKg: weightKg,
      heightCm: heightCm,
      age: age,
      sex: sex,
      bmr: bmr,
      forceComplete: forceComplete,
    );
    if (res != null && res.complete) {
      await db.setKv(
        'onboarding_schedule',
        jsonEncode({
          'summary': res.summary,
          'activityLevel': res.activityLevel,
          'estimatedMaintenanceKcal': res.estimatedMaintenanceKcal,
          'rationale': res.rationale,
        }),
      );
    }
    return res;
  }

  /// Step 2: Analyze health issues via AI in chat format (no offline fallback).
  /// Stores analyzed conditions & notes in SQLite when complete.
  Future<HealthAnalysis?> analyzeOnboardingHealth({
    required List<ChatTurn> dialogue,
    bool forceComplete = false,
  }) async {
    if (!coach.hasAi) return null;
    final res = await coach.analyzeHealthIssues(
      dialogue: dialogue,
      forceComplete: forceComplete,
    );
    if (res != null && res.complete) {
      await db.setKv(
        'onboarding_health',
        jsonEncode({
          'summary': res.summary,
          'conditions': res.conditions,
          'constraints': res.constraints,
          'notesForCoach': res.notesForCoach,
        }),
      );
      if (res.notesForCoach.isNotEmpty) {
        notes = res.notesForCoach;
        await db.setKv('notes', notes);
      }
    }
    return res;
  }

  /// Step 4: Generate exact ScientificPlan via AI (no offline fallback).
  Future<ScientificPlan?> generateScientificOnboardingPlan({
    required int age,
    required String sex,
    required double weightKg,
    required double heightCm,
    required String goal, // lose | gain | bodybuilding | maintain
    required double expectedChange1MonthKg,
    required ScheduleAnalysis schedule,
    required HealthAnalysis health,
  }) async {
    if (!coach.hasAi) return null;
    final mappedGoal = goal == 'bodybuilding' ? 'gain' : goal;
    final targetW = mappedGoal == 'lose'
        ? weightKg - expectedChange1MonthKg
        : (mappedGoal == 'gain' ? weightKg + expectedChange1MonthKg : weightKg);
    final draft = UserProfile(
      name: 'User',
      age: age,
      sex: sex,
      heightCm: heightCm,
      weightKg: weightKg,
      targetWeightKg: targetW,
      activity: schedule.activityLevel,
      goal: mappedGoal,
      weeklyRateKg: expectedChange1MonthKg * 7 / 30,
      vegetarian: false,
      why: '',
      weakMoments: '',
      estimatedMaintenanceKcal: schedule.estimatedMaintenanceKcal,
    );
    final base = NutritionCalc.targets(draft);
    final minSafe = (sex == 'male' ? AppConfig.minKcalMale : AppConfig.minKcalFemale).toDouble();
    return coach.createScientificPlan(
      age: age,
      sex: sex,
      weightKg: weightKg,
      heightCm: heightCm,
      goal: goal,
      expectedChange1MonthKg: expectedChange1MonthKg,
      schedule: schedule,
      health: health,
      baselineKcal: base.calories,
      baselineProteinG: base.protein,
      minSafeKcal: minSafe,
    );
  }

  /// Persists the completed onboarding profile, scientific plan, and targets to SQLite.
  Future<void> saveScientificOnboarding({
    required UserProfile profileData,
    required ScientificPlan scientificPlan,
  }) async {
    await db.setKv(
      'scientific_plan',
      jsonEncode({
        'calories': scientificPlan.calories,
        'protein': scientificPlan.proteinG,
        'carbs': scientificPlan.carbsG,
        'fat': scientificPlan.fatG,
        'sugarMax': scientificPlan.sugarMaxG,
        'stepTarget': scientificPlan.stepTarget,
        'rationale': scientificPlan.rationale,
      }),
    );
    await updateSettings(settings.copyWith(stepTarget: scientificPlan.stepTarget));
    await saveProfile(profileData, first: true);
    final b = NutritionCalc.bmr(profileData);
    final t = profileData.estimatedMaintenanceKcal ?? NutritionCalc.tdee(profileData);
    targets = Targets(
      bmr: b,
      tdee: t,
      calories: scientificPlan.calories,
      protein: scientificPlan.proteinG,
      carbs: scientificPlan.carbsG,
      fat: scientificPlan.fatG,
      sugarMax: scientificPlan.sugarMaxG,
      dailyDeficit: t - scientificPlan.calories,
      clamped: false,
      note: scientificPlan.rationale,
    );
    notifyListeners();
  }

  Future<void> _afterFirstSetup() async {
    await notifier.requestPermission();
    _armMidnight();
    await rescheduleReminders();
  }

  /// Asks the AI to tune the day-scoring formula for the goal. Falls back to
  /// the goal-based formula when no AI answers.
  Future<void> regeneratePlan() async {
    if (profile == null || targets == null) return;
    planBusy = true;
    notifyListeners();
    final base = PlanBuilder.defaults(profile!, stepGoal: settings.stepTarget);
    var next = base;
    try {
      final ai = await coach.planFromAi(goalFacts: _goalFacts(), base: base);
      if (ai != null) next = ai;
    } catch (_) {}
    plan = next;
    await db.setKv('plan', jsonEncode(plan.toJson()));
    planBusy = false;
    notifyListeners();
  }

  String formulaFacts() =>
      profile == null ? '' : FormulaFacts.build(profile!, targets!, plan, settings.stepTarget);

  int _sig(String s) {
    var h = 7;
    for (final c in s.codeUnits) {
      h = (h * 31 + c) & 0x3fffffff;
    }
    return h;
  }

  /// The "Explain" sheet. Generated once by the AI and stored; it is only made
  /// again when the profile or plan numbers change.
  Future<String> formulaExplanation() async {
    if (profile == null) return '';
    final facts = formulaFacts();
    final sig = _sig(facts).toString();
    try {
      final cached = await db.getKv('formula_explain');
      if (cached != null) {
        final j = jsonDecode(cached) as Map<String, dynamic>;
        if (j['sig'] == sig && (j['text'] ?? '').toString().isNotEmpty) return j['text'] as String;
      }
    } catch (_) {}
    String? text;
    if (coach.hasAi) {
      try {
        text = await coach.explainFormula(facts, profile!.name);
      } catch (_) {}
    }
    if (text == null) {
      return '${FormulaFacts.fallback(profile!, targets!, plan, settings.stepTarget)}\n'
          '_AI is not reachable right now, so this is the plain version. Open Explain again later for the friendly one._';
    }
    await db.setKv('formula_explain', jsonEncode({'sig': sig, 'text': text}));
    return text;
  }

  Future<void> updateSettings(AppSettings s) async {
    final stepsChanged = s.stepTarget != settings.stepTarget;
    settings = s;
    await db.setKv('settings', jsonEncode(s.toJson()));
    if (stepsChanged) {
      plan = plan.copyWith(stepGoal: s.stepTarget);
      await db.setKv('plan', jsonEncode(plan.toJson()));
    }
    await rescheduleReminders();
    notifyListeners();
  }

  Future<void> saveAiKeys({
    required String gemini,
    required String groq,
    required String openRouter,
    required String customUrl,
    required String customKey,
    required String customModel,
  }) async {
    await prefs.setString('ai_gemini', gemini.trim());
    await prefs.setString('ai_groq', groq.trim());
    await prefs.setString('ai_openrouter', openRouter.trim());
    await prefs.setString('ai_custom_url', customUrl.trim());
    await prefs.setString('ai_custom_key', customKey.trim());
    await prefs.setString('ai_custom_model', customModel.trim());
    coach.updateSettings(AiSettings.fromPrefs(prefs));
    notifyListeners();
  }

  Future<void> saveNotes(String text) async {
    notes = text;
    await db.setKv('notes', text);
    notifyListeners();
  }

  // ------------------------------------------------------------------ steps
  Future<bool> connectHealth() async {
    stepsAllowed = await health.connect();
    await prefs.setBool('health_on', stepsAllowed);
    if (stepsAllowed) await syncSteps(days: 7);
    notifyListeners();
    return stepsAllowed;
  }

  Future<void> syncSteps({int days = 1}) async {
    if (!stepsAllowed) return;
    final today = dayStart(DateTime.now());
    for (var i = days - 1; i >= 0; i--) {
      final r = await health.readDay(addDays(today, -i));
      if (r != null) await db.upsertSteps(r);
    }
    final s = await db.stepsBetween(today, today);
    todaySteps = s.isEmpty ? null : s.first;
    notifyListeners();
  }

  Future<void> setManualSteps(int steps) async {
    final d = StepDay(day: dayStart(DateTime.now()), steps: steps, distanceKm: 0, manual: true);
    await db.upsertSteps(d);
    todaySteps = d;
    notifyListeners();
  }

  // --------------------------------------------------------------- verdicts
  Future<DayVerdict> _finalizeDay(DateTime d) async {
    final logs = await db.logsBetween(d, addDays(d, 1));
    final st = await db.stepsBetween(d, d);
    final stepCount = st.isEmpty ? 0 : st.first.steps;
    final dist = st.isEmpty ? 0.0 : st.first.distanceKm;
    final breaks = promises.fold<int>(0, (s, p) => s + p.breaksOn(d));
    final exs = await db.exercisesBetween(d, addDays(d, 1));
    final tot = DayTotals.from(logs);
    final rep = profile == null
        ? EnergyReport.empty
        : EnergyBalance.compute(
            profile: profile!,
            logs: logs,
            steps: stepCount,
            distanceKm: dist,
            exercises: exs,
            burnCalibration: _burnCal);
    final sc = DayScorer.score(
      DayInput(totals: tot, steps: stepCount, promiseBreaks: breaks),
      plan,
      calTarget: calTarget,
      proteinTarget: proteinTarget,
    );
    final burned = profile == null
        ? 0.0
        : ActivityCalc.stepsKcal(
            steps: stepCount,
            distanceKm: dist,
            weightKg: profile!.weightKg,
            heightCm: profile!.heightCm);
    final v = DayVerdict(
      day: d,
      score: sc.total,
      verdict: logs.isEmpty ? 'unlogged' : sc.verdict,
      kcal: tot.kcal,
      target: calTarget,
      goodKcal: tot.good,
      badKcal: tot.bad,
      protein: tot.protein,
      steps: stepCount,
      burned: burned,
      reasons: sc.reasons,
      decidedAt: DateTime.now(),
      burnTotal: rep.burn,
      exerciseKcal: rep.exerciseKcal,
      fatKg: rep.fatKg,
      fatLow: rep.fatLow,
      fatHigh: rep.fatHigh,
      estimatedItems: rep.estimatedItems,
      sigma: rep.sigma,
    );
    await db.upsertVerdict(v);
    return v;
  }

  /// One line comparing a finished day with the goal pace.
  String paceLineFor(DayVerdict v) {
    if (profile == null || !v.hasReport) return '';
    final rep = EnergyReport(
        intake: v.kcal, base: 0, stepsKcal: 0, exerciseKcal: v.exerciseKcal, burn: v.burnTotal,
        net: v.netKcal, sigma: v.sigma, fatKg: v.fatKg, fatLow: v.fatLow, fatHigh: v.fatHigh,
        estimatedItems: v.estimatedItems, items: 1);
    return EnergyBalance.paceLine(rep, profile!);
  }

  String _dayReportMessage(DayVerdict v) {
    if (!v.hasReport) {
      return '${fmtDate(v.day)}: you logged nothing, so I cannot estimate what happened to your weight. '
          'Log everything today, even the small things.';
    }
    final rep = EnergyReport(
        intake: v.kcal, base: 0, stepsKcal: 0, exerciseKcal: v.exerciseKcal, burn: v.burnTotal,
        net: v.netKcal, sigma: v.sigma, fatKg: v.fatKg, fatLow: v.fatLow, fatHigh: v.fatHigh,
        estimatedItems: v.estimatedItems, items: 1);
    final b = StringBuffer('${fmtDate(v.day)}: you ${v.headline} (estimated). ');
    b.write('Ate ${v.kcal.round()} kcal, burned about ${v.burnTotal.round()} '
        '(${v.steps} steps, exercise ${v.exerciseKcal.round()} kcal). ');
    if (profile != null) b.write('${EnergyBalance.paceLine(rep, profile!)} ');
    if (v.estimatedItems > 0) {
      b.write('${v.estimatedItems} item(s) were AI estimates, so the range is wider. ');
    }
    b.write('The scale can differ by up to a kg from water and food in your gut; this is the fat estimate.');
    return b.toString();
  }

  /// The "12 am" report. Runs on every app open and at midnight if the app is
  /// running, and catches up on every day missed (up to 60).
  Future<void> finalizePastDays() async {
    if (profile == null) return;
    final startStr = await db.getKv('start_day');
    if (startStr == null) return;
    final today = dayStart(DateTime.now());
    var d = parseDayKey(startStr);
    final earliest = addDays(today, -60);
    if (d.isBefore(earliest)) d = earliest;
    final known = verdicts.map((v) => dayKey(v.day)).toSet();
    DayVerdict? latest;
    while (d.isBefore(today)) {
      if (!known.contains(dayKey(d))) latest = await _finalizeDay(d);
      d = addDays(d, 1);
    }
    if (latest != null) {
      verdicts = await db.allVerdicts();
      _recalibrate();
      await _say(_dayReportMessage(latest), 'app');
      notifyListeners();
    }
  }

  // --------------------------------------------------------------- reminders
  Future<void> rescheduleReminders() async {
    if (!settings.remindersOn || profile == null) {
      await notifier.cancelAll();
      return;
    }
    final n = <ScheduledNote>[
      ScheduledNote(1, 'Breakfast logged?',
          'Tell ArogyaCharya what you ate. What you do not log, you cannot control.', settings.breakfastMin),
      ScheduledNote(2, 'Lunch check-in', 'Log lunch. Protein first.', settings.lunchMin),
      ScheduledNote(3, 'Evening check-in',
          'Craving hour is near. Decide your snack now, before the craving does.', settings.eveningMin),
      ScheduledNote(
          4, 'Dinner check-in', 'Log dinner and close the day strong.', settings.dinnerMin),
      const ScheduledNote(5, 'Your day has been scored',
          'Open ArogyaCharya to see how yesterday moved your weight.', 5),
    ];
    final active = activePromises;
    if (active.isNotEmpty) {
      final body = active
          .take(3)
          .map((p) => 'No ${p.food}: day ${p.dayNumber(now)}/${p.durationDays}'
              '${p.breakCount > 0 ? ' (${p.breakCount} breaks)' : ''}')
          .join(' | ');
      n.add(ScheduledNote(6, 'Your promises today', body, settings.promiseMin));
    }
    try {
      final recent = await db.logsBetween(addDays(dayStart(now), -21), addDays(dayStart(now), 1));
      final peak = RulesEngine.peakCravingHour(recent, settings.lateHour, now);
      if (peak != null) {
        n.add(ScheduledNote(7, 'Craving hour',
            'You usually snack around now. Water first, wait 15 minutes, then decide.',
            (peak * 60 - 10).clamp(0, 23 * 60 + 50).toInt()));
      }
    } catch (_) {}
    await notifier.rescheduleAll(n);
  }

  Future<void> setRemindersOn(bool on) async {
    if (on) await notifier.requestPermission();
    await updateSettings(settings.copyWith(remindersOn: on));
  }

  // -------------------------------------------------------------- food log
  String _mealFor(DateTime t) {
    final m = t.hour * 60 + t.minute;
    if (m >= 5 * 60 && m < 11 * 60) return 'breakfast';
    if (m >= 11 * 60 && m < 15 * 60 + 30) return 'lunch';
    if (m >= 15 * 60 + 30 && m < 19 * 60) return 'snack';
    if (m >= 19 * 60 && m < 22 * 60 + 30) return 'dinner';
    return 'snack';
  }

  FoodModifiers? defaultModifiersFor(String foodId) {
    final entry = _modDefaults[foodId];
    if (entry == null || entry['default'] is! Map) return null;
    return FoodModifiers.fromJson(Map<String, dynamic>.from(entry['default'] as Map));
  }

  bool hasSavedDefaultFor(String foodId) =>
      _modDefaults[foodId]?['default'] is Map;

  Future<void> recordModifierChoice(String foodId, FoodModifiers mods) async {
    if (mods.isDefault) return;
    final sig = mods.signature();
    final cur = _modDefaults[foodId] ?? <String, dynamic>{};
    final prevSig = cur['lastSig'] as String?;
    final prevCount = (cur['count'] as num?)?.toInt() ?? 0;
    final newCount = prevSig == sig ? prevCount + 1 : 1;
    final updated = <String, dynamic>{
      'lastSig': sig,
      'count': newCount,
      if (newCount >= FoodModifiersConfig.defaultPromotionThreshold) 'default': mods.toJson()
      else if (cur['default'] != null) 'default': cur['default'],
    };
    _modDefaults[foodId] = updated;
    await db.setKv('food_modifier_defaults_v1', jsonEncode(_modDefaults));
  }

  Future<void> resetDefaultModifiers(String foodId) async {
    _modDefaults.remove(foodId);
    await db.setKv('food_modifier_defaults_v1', jsonEncode(_modDefaults));
    notifyListeners();
  }

  MealPart _partFor(_Pick pk) {
    final f = pk.food, q = pk.qty;
    final mods = pk.modifiers;
    final useCalc = mods != null || f.per100g != null;
    if (useCalc) {
      final m = mods ?? const FoodModifiers();
      final calc = FoodModifierCalc.calculate(
        food: f,
        servings: q,
        modifiers: m,
        gheeRow: gheeFood,
      );
      final desc = m.describe(food: f);
      final displayName = desc.isEmpty ? f.name : '${f.name} · $desc';
      return MealPart(
        name: displayName,
        qty: q,
        unit: f.unit,
        kcal: calc.kcal,
        protein: calc.protein ?? 0,
        carbs: calc.carbs ?? 0,
        fat: calc.fat ?? 0,
        satFat: calc.satFat ?? 0,
        sugar: calc.totalSugar ?? 0,
        fiber: calc.fiber ?? 0,
        sodium: calc.sodium ?? 0,
        cholesterol: calc.cholesterol ?? 0,
        iron: calc.iron ?? 0,
        zinc: calc.zinc ?? 0,
        quality: FoodQuality.classifyParts(f.tags, calc.kcal, calc.protein ?? 0),
        foodId: f.id,
        estimated: pk.estimated,
        unc: pk.unc,
        modifiers: m.isDefault ? null : m.toJson(),
        nutrientSnapshot: calc.nutrients,
      );
    }
    return MealPart(
      name: f.name,
      qty: q,
      unit: f.unit,
      kcal: f.kcal * q,
      protein: f.protein * q,
      carbs: f.carbs * q,
      fat: f.fat * q,
      satFat: f.satFat * q,
      sugar: f.sugar * q,
      fiber: f.fiber * q,
      sodium: f.sodium * q,
      cholesterol: f.cholesterol * q,
      iron: f.iron * q,
      zinc: f.zinc * q,
      quality: FoodQuality.classify(f),
      foodId: f.id,
      estimated: pk.estimated,
      unc: pk.unc,
    );
  }

  /// A meal named in the message gets a believable time today, so logging
  /// breakfast at night is not counted as late-night eating.
  DateTime _timeFor(String meal) {
    if (meal == _mealFor(now)) return DateTime.now();
    final h = const {'breakfast': 8, 'lunch': 13, 'snack': 17, 'dinner': 20}[meal];
    if (h == null) return DateTime.now();
    final t = DateTime(now.year, now.month, now.day, h, 30);
    return t.isAfter(DateTime.now()) ? DateTime.now() : t;
  }

  String _mealLabel(String m) => m.isEmpty ? 'meal' : m[0].toUpperCase() + m.substring(1);

  double? _unitGrams(FoodItem f) {
    if (f.gramsPerUnit != null) return f.gramsPerUnit;
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*g\b').firstMatch(f.unit);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  String _todayLine() {
    final t = totals;
    final left = remaining;
    final split = t.kcal > 0
        ? ' Good ${(t.goodShare * 100).round()}% | Okay ${(t.okShare * 100).round()}% | Bad ${(t.badShare * 100).round()}%.'
        : '';
    return 'Today: ${t.kcal.round()} / ${calTarget.round()} kcal, '
        '${left >= 0 ? '${left.round()} left' : '${(-left).round()} over'}.$split';
  }

  Future<void> _recordBreak(Promise p) async {
    final upd = p.copyWith(breaks: [...p.breaks, DateTime.now()]);
    await db.upsertPromise(upd);
    final i = promises.indexWhere((x) => x.id == p.id);
    if (i >= 0) promises[i] = upd;
  }

  Future<void> _recordResist(Promise p) async {
    final upd = p.copyWith(resists: [...p.resists, DateTime.now()]);
    await db.upsertPromise(upd);
    final i = promises.indexWhere((x) => x.id == p.id);
    if (i >= 0) promises[i] = upd;
  }

  Promise? _promiseById(String? id) {
    if (id == null) return null;
    for (final p in promises) {
      if (p.id == id) return p;
    }
    return null;
  }

  // ------------------------------------------------------------ food watch
  Future<List<LogEntry>> _weekLogs() =>
      db.logsBetween(addDays(dayStart(now), -6), addDays(dayStart(now), 1));

  String _ratingKey(FoodItem f) => '${f.id}|${profile!.goal}|${notes.trim().hashCode}';

  RiskResult _risk(FoodItem f) {
    final base = FoodRisk.assess(f, goal: profile!.goal, calTarget: targets!.calories);
    final c = _ratings[_ratingKey(f)];
    if (c == null) return base;
    final i = c.indexOf('|');
    final aiTier = i < 0 ? c : c.substring(0, i);
    final why = i < 0 ? '' : c.substring(i + 1);
    final tier = FoodRisk.limitShift(base.tier, aiTier);
    if (tier == base.tier) return base;
    return RiskResult(f, tier, base.harm, base.share, why.isEmpty ? base.why : why);
  }

  /// One AI call rates every food not rated yet for this person. Never blocks logging.
  Future<void> _ensureRatings(List<FoodItem> foods) async {
    if (!coach.hasAi || profile == null) return;
    final todo = <String, FoodItem>{};
    for (final f in foods) {
      if (f.id.startsWith('est_')) continue;
      if (!_ratings.containsKey(_ratingKey(f))) todo[f.name] = f;
    }
    if (todo.isEmpty) return;
    try {
      final lines = todo.values
          .map((f) =>
              '${f.name} | ${f.kcal.round()} kcal per ${f.unit} | ${f.protein.round()} g | ${f.tags.join(',')}')
          .toList();
      final facts = StringBuffer(_goalFacts());
      if (notes.trim().isNotEmpty) facts.write('\nPersonal and health notes: ${notes.trim()}');
      final r = await coach.rateFoods(personFacts: facts.toString(), foodLines: lines);
      if (r == null) return;
      r.forEach((name, rating) {
        final f = todo[name];
        if (f != null) _ratings[_ratingKey(f)] = '${rating.tier}|${rating.why}';
      });
      if (_ratings.length > 600) {
        _ratings = Map.fromEntries(_ratings.entries.toList().sublist(_ratings.length - 400));
      }
      await db.setKv('food_ratings', jsonEncode(_ratings));
    } catch (_) {}
  }

  Future<InputResult> _doFoodGuide() async {
    final p = profile!;
    final goalLine = p.goal == 'lose'
        ? 'lose about ${fmtNum(p.monthlyChangeKg.abs(), 1)} kg in 30 days'
        : (p.goal == 'gain'
            ? 'gain about ${fmtNum(p.monthlyChangeKg.abs(), 1)} kg in 30 days'
            : 'maintain weight');
    return InputResult(
        FoodGuide.build(
            foods: [..._bundled, ...customFoods],
            goal: p.goal,
            calTarget: targets!.calories,
            goalLine: goalLine),
        'app');
  }

  Future<InputResult> _logPicks(
    List<_Pick> picks,
    String meal, {
    List<_Unknown> unknown = const [],
    List<String> extraNotes = const [],
    required String userText,
    required List<ChatTurn> history,
  }) async {
    final logged = <LogEntry>[];
    final broken = <Promise>[];
    final seen = <String>{};
    final parts = <MealPart>[];
    final byMeal = <String, List<MealPart>>{};
    final pmByMeal = <String, String>{};
    for (final pk in picks) {
      final pm = PromiseMatcher.firstMatch(
        names: [...pk.food.phrases, pk.query],
        tags: pk.food.tags.toSet(),
        promises: promises,
        now: now,
      );
      final part = _partFor(pk);
      final m = pk.meal ?? meal;
      parts.add(part);
      byMeal.putIfAbsent(m, () => []).add(part);
      if (pm != null) {
        pmByMeal.putIfAbsent(m, () => pm.id);
        if (seen.add(pm.id)) broken.add(pm);
      }
    }
    // Each meal is ONE entry (breakfast, lunch ... when the message had several).
    for (final en in byMeal.entries) {
      final e = LogEntry.fromParts(
          id: newId(),
          time: _timeFor(en.key),
          meal: en.key,
          parts: en.value,
          promiseId: pmByMeal[en.key]);
      await db.insertLog(e);
      logged.add(e);
    }
    for (final p in broken) {
      await _recordBreak(p);
    }
    await _loadToday();

    final b = StringBuffer();
    if (logged.isNotEmpty) {
      for (final e in logged) {
        if (e.parts.length <= 1) {
          b.writeln('Logged **${_mealLabel(e.meal).toLowerCase()}**: ${e.qty == 1 ? '' : '${fmtNum(e.qty)}x '}${e.name} '
              '(${e.kcal.round()} kcal${e.estimated ? ', estimated' : ''}, ${FoodQuality.label(e.quality).toLowerCase()}).');
        } else {
          b.writeln('Logged your **${_mealLabel(e.meal).toLowerCase()}** as one meal: **${e.kcal.round()} kcal** in total.');
          for (final pt in e.parts) {
            b.writeln('- ${pt.qty == 1 ? '' : '${fmtNum(pt.qty)}x '}${pt.name}: ${pt.kcal.round()} kcal${pt.estimated ? ' (estimated)' : ''}');
          }
        }
      }
      b.write(_todayLine());
    }
    if (extraNotes.isNotEmpty) {
      b.writeln();
      b.writeln();
      b.write(extraNotes.join('\n'));
    }
    if (unknown.isNotEmpty) {
      if (logged.isNotEmpty || extraNotes.isNotEmpty) {
        b.writeln();
        b.writeln();
      }
      final pe = _Pending([...unknown], meal)..stage = 'missing_food';
      _pending = pe;
      final first = unknown.first.display;
      final q = 'I don\'t have "$first" in the database. Should I search for its nutrition online, or do you want to share its recipe/ingredients?';
      pendingQuestion = q;
      b.write(q);
    }

    var source = 'app';
    if (broken.isNotEmpty) {
      final p = _promiseById(broken.first.id) ?? broken.first;
      final swaps = swapFinder.find(
          '${p.food} ${logged.map((e) => e.name).join(' ')}',
          tags: p.tags.toSet(),
          vegetarian: profile!.vegetarian);
      final offline = OfflineCoach.promiseBroken(
          name: profile!.name, promise: p, now: now, swaps: swaps);
      busy = true;
      notifyListeners();
      final r = await coach.ask(
        facts: _facts(swaps: swaps),
        situation:
            'The user just logged food that BREAKS their promise "no ${p.food}". Break count is now ${p.breakCount}. '
            'Be firm and honest, own it without shaming, state the new break count, and give them a concrete plan for the next craving.',
        userMessage: userText,
        history: history,
        offline: offline,
      );
      busy = false;
      source = r.source;
      b.writeln();
      b.writeln();
      b.write('PROMISE BROKEN: ${p.food} (break #${p.breakCount}). ${r.text}');
    }
    return InputResult(b.toString().trim(), source, logged: logged.isNotEmpty);
  }

  static const _noFoodMsg =
      'I could not find any food in that. Try: "3 puri and a matar sabji for dinner".';

  /// Free text -> logged food. Uses a local 0-token fast-path for exact items,
  /// and a token-efficient AI extractor + Top-K local candidate matcher otherwise.
  Future<InputResult> _doLog(String text, List<ChatTurn> hist,
      {bool mayAsk = true, String? fallbackText}) async {
    final mp = MealParser.parse(fallbackText ?? text);
    if (mp.pastDay) {
      return const InputResult(
          'I only log what you eat today. If you ate it today, tell me again without "yesterday".',
          'app');
    }

    // 1. 0-token local fast-path for simple, unambiguous meal logs.
    final low = text.toLowerCase();
    final hasExtraTalk = text.contains('?') ||
        low.contains('resist') ||
        low.contains('worried') ||
        low.contains('avoid');
    if (!hasExtraTalk && mp.items.isNotEmpty) {
      var allExact = true;
      for (final it in mp.items) {
        final m = foodSearch.search(it.query, limit: 1);
        if (m.isEmpty || m.first.score < 0.80) {
          allExact = false;
          break;
        }
      }
      if (allExact) return _logFromCode(mp, fallbackText ?? text, hist);
    }

    // 2. Check cached phrase results first so the same phrase never calls AI again.
    final cacheKey = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    final cached = _phraseCache[cacheKey];
    if (cached != null) {
      final items = (cached['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ExtractedEatenItem(
                (e['phrase'] ?? e['name'] ?? '').toString(),
                (e['name'] ?? '').toString(),
                ((e['qty'] ?? 1) as num).toDouble(),
                '',
                e['meal']?.toString(),
                e['modifiers'] is Map ? Map<String, dynamic>.from(e['modifiers'] as Map) : null,
              ))
          .where((it) => it.name.isNotEmpty)
          .toList();
      if (items.isNotEmpty) {
        final ext = ExtractedMealIntent(
          isLog: true,
          meal: cached['meal']?.toString(),
          eaten: items,
          resisted: const [],
          userQuestion: null,
        );
        return _logFromExtracted(ext, mp.meal, text, hist, mayAsk: mayAsk, fallbackText: fallbackText);
      }
    }

    // 3. Token-efficient AI extraction (no food DB sent in prompt; returns food, qty, modifiers only).
    if (coach.hasAi) {
      ExtractedMealIntent? ext;
      busy = true;
      notifyListeners();
      try {
        ext = await coach.extractMealIntent(text: text, clock: fmtTime(now), history: hist);
      } catch (_) {}
      busy = false;

      if (ext != null) {
        if (!ext.isLog) return _doChat(text, hist);
        if (ext.eaten.isNotEmpty) {
          // Cache confirmed phrase extraction so the same phrase never calls AI again.
          _phraseCache[cacheKey] = {
            'meal': ext.meal,
            'items': [
              for (final it in ext.eaten)
                {
                  'phrase': it.phrase,
                  'name': it.name,
                  'qty': it.qty,
                  if (it.meal != null) 'meal': it.meal,
                  if (it.modifiers != null) 'modifiers': it.modifiers,
                },
            ],
          };
          await db.setKv('phrase_modifier_cache_v1', jsonEncode(_phraseCache));
          return _logFromExtracted(ext, mp.meal, text, hist, mayAsk: mayAsk, fallbackText: fallbackText);
        }
      }
    }
    return _logFromCode(mp, fallbackText ?? text, hist);
  }

  Future<InputResult> _logFromExtracted(
    ExtractedMealIntent ext,
    String? mealHint,
    String text,
    List<ChatTurn> hist, {
    required bool mayAsk,
    String? fallbackText,
  }) async {
    // Handle any resisted cravings mentioned in the same sentence.
    for (final r in ext.resisted) {
      final pm = PromiseMatcher.firstMatch(names: [r], tags: const {}, promises: promises, now: now);
      if (pm != null && pm.isInEffect(now)) {
        await _recordResist(pm);
      }
    }

    final picks = <_Pick>[];
    final unknown = <_Unknown>[];
    final extraNotes = <String>[];

    for (final it in ext.eaten) {
      final matches = foodSearch.search(it.name, limit: 5);
      final isClearSingle = matches.isNotEmpty &&
          matches.first.score >= 0.92 &&
          (matches.length == 1 || matches[1].score < matches.first.score - 0.08);
      if (isClearSingle && it.notes.isEmpty) {
        final mods = it.toFoodModifiers();
        picks.add(_Pick(
          matches.first.food,
          it.qty,
          it.phrase,
          meal: it.meal,
          modifiers: mods.isDefault ? null : mods,
        ));
        continue;
      }

      if (matches.isNotEmpty && mayAsk) {
        final opts = matches.take(4).map((m) => m.food).toList();
        final pe = _Pending([], ext.meal ?? mealHint ?? _mealFor(now))
          ..stage = 'pick_option'
          ..options = opts
          ..optionQty = it.qty
          ..optionQuery = it.name
          ..optionMeal = it.meal
          ..orig = fallbackText ?? text;
        _pending = pe;
        final buf = StringBuffer(
            'Which one did you eat for "${it.name}"? Reply with a number (1-${opts.length}), "online" to look up "${it.name}", or "skip":\n');
        for (var i = 0; i < opts.length; i++) {
          final f = opts[i];
          buf.writeln('${i + 1}. ${f.name} (${f.kcal.round()} kcal per ${f.unit})');
        }
        final q = buf.toString().trim();
        pendingQuestion = q;
        return InputResult(q, 'app');
      }

      if (matches.isNotEmpty && coach.hasAi) {
        final lines = matches
            .map((m) =>
                '${m.food.id} | ${m.food.name} | ${m.food.unit} | ${m.food.kcal.round()} kcal | P:${m.food.protein}g | C:${m.food.carbs}g | F:${m.food.fat}g')
            .toList();
        busy = true;
        notifyListeners();
        final cand = await coach.matchAndAdjustCandidate(
          dishQuery: it.name,
          userDetails: it.notes,
          candidateLines: lines,
          mayAsk: mayAsk,
        );
        busy = false;

        if (cand != null) {
          if (cand.ask != null && mayAsk) {
            final pe = _Pending([], ext.meal ?? mealHint ?? _mealFor(now));
            pe.stage = 'clarify';
            pe.orig = fallbackText ?? text;
            _pending = pe;
            pendingQuestion = cand.ask;
            return InputResult(cand.ask!, 'app');
          }
          final base = (cand.baseId != null ? _foodById(cand.baseId!) : null) ?? matches.first.food;
          if ((cand.multiplier - 1.0).abs() >= 0.05 || matches.first.score < 0.75) {
            final adjusted = base.scaled(
              cand.multiplier,
              newId: 'cu_${newId()}',
              newName: _niceName(it.name),
              asCustom: true,
            );
            await db.upsertCustomFood(adjusted);
            customFoods.add(adjusted);
            _rebuildFoodIndex();
            picks.add(_Pick(adjusted, it.qty, it.phrase, unc: 0.18, estimated: true, meal: it.meal));
            extraNotes.add('Matched "${adjusted.name}" from ${base.name} and saved for future 0-token logs.');
            continue;
          }
          picks.add(_Pick(base, it.qty, it.phrase, meal: it.meal));
          continue;
        }
      }

      if (matches.isNotEmpty && matches.first.score >= 0.60) {
        picks.add(_Pick(matches.first.food, it.qty, it.phrase, meal: it.meal));
      } else {
        unknown.add(_Unknown(_niceName(it.name), it.qty, meal: it.meal));
      }
    }

    if (picks.isEmpty && unknown.isEmpty) {
      return const InputResult(_noFoodMsg, 'app');
    }

    final meal = ext.meal ?? mealHint ?? _mealFor(now);
    if (picks.isEmpty && unknown.isNotEmpty) {
      final pe = _Pending(unknown, meal)..stage = 'missing_food';
      _pending = pe;
      final first = unknown.first.display;
      final q = 'I don\'t have "$first" in the database. Should I search for its nutrition online, or do you want to share its recipe/ingredients?';
      pendingQuestion = q;
      return InputResult(q, 'app');
    }

    if (picks.isEmpty) return const InputResult(_noFoodMsg, 'app');

    final res = await _logPicks(picks, meal, unknown: unknown, userText: text, history: hist, extraNotes: extraNotes);
    if ((ext.resisted.isNotEmpty || ext.userQuestion != null) && coach.hasAi) {
      final sit = StringBuffer('The user just logged their $meal. ');
      if (ext.resisted.isNotEmpty) {
        sit.write('They also resisted eating: ${ext.resisted.join(', ')}! Praise this specifically and mention how it protected their sugar/calorie budget. ');
      }
      if (ext.userQuestion != null) {
        sit.write('Answer their question briefly using FACTS: "${ext.userQuestion}".');
      }
      busy = true;
      notifyListeners();
      final reply = await coach.ask(
        facts: _facts(),
        situation: sit.toString(),
        userMessage: text,
        history: hist,
        offline: res.reply,
      );
      busy = false;
      return InputResult('${res.reply}\n\n${reply.text}', reply.source, logged: true);
    }
    return res;
  }

  String _foodListForAi() =>
      [...customFoods, ..._bundled.take(40)].map((f) => '${f.id}|${f.name}|${f.unit}').join('\n');

  FoodItem? _foodById(String id) {
    for (final f in _bundled) {
      if (f.id == id) return f;
    }
    for (final f in customFoods) {
      if (f.id == id) return f;
    }
    return null;
  }

  Future<void> saveCustomDish(FoodItem dish) async {
    await db.upsertCustomFood(dish);
    final idx = customFoods.indexWhere((f) => f.id == dish.id);
    if (idx >= 0) {
      customFoods[idx] = dish;
    } else {
      customFoods.add(dish);
    }
    _rebuildFoodIndex();
    notifyListeners();
  }

  Future<void> deleteCustomDish(String id) async {
    await db.deleteCustomFood(id);
    customFoods.removeWhere((f) => f.id == id);
    _rebuildFoodIndex();
    notifyListeners();
  }

  /// Chronological AI analysis of today's food logs (cached in SQLite).
  /// - If no new logs were added since last analysis: returns cached (0 tokens).
  /// - If only new logs were added at the end: analyzes only the new logs incrementally.
  Future<DayTimelineAnalysis?> analyzeTodayTimeline() async {
    if (profile == null || todayLogs.isEmpty) return null;
    final sorted = List<LogEntry>.from(todayLogs)..sort((a, b) => a.time.compareTo(b.time));
    final todayKey = dayKey(now);
    final sigs = sorted.map((e) => '${e.id}:${e.kcal.round()}:${e.name}').toList();

    String fmtLine(int i, LogEntry e) =>
        '[$i] ${fmtTime(e.time)} (${e.meal}): ${e.qty == 1 ? '' : '${fmtNum(e.qty)}x '}${e.name} '
        '(${e.kcal.round()} kcal | P:${fmtNum(e.protein, 1)}g | C:${fmtNum(e.carbs, 1)}g | F:${fmtNum(e.fat, 1)}g | '
        'Sugar:${fmtNum(e.sugar, 1)}g | SatFat:${fmtNum(e.satFat, 1)}g | quality:${e.quality})';

    DayTimelineAnalysis? cached;
    List<String> cachedSigs = const [];
    try {
      final raw = await db.getKv('day_timeline_cache');
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        if (j['day'] == todayKey && j['sigs'] is List && j['analysis'] is Map) {
          cachedSigs = (j['sigs'] as List).map((e) => e.toString()).toList();
          cached = DayTimelineAnalysis.fromJson(Map<String, dynamic>.from(j['analysis'] as Map));
        }
      }
    } catch (_) {}

    // 1. Exact match -> 0 AI tokens!
    if (cached != null &&
        cachedSigs.length == sigs.length &&
        List.generate(sigs.length, (i) => cachedSigs[i] == sigs[i]).every((ok) => ok)) {
      return cached;
    }

    if (!coach.hasAi) return null;

    DayTimelineAnalysis? result;
    // 2. Prefix match (only new food(s) added at the end) -> incremental analysis!
    final isPrefix = cached != null &&
        cachedSigs.isNotEmpty &&
        sigs.length > cachedSigs.length &&
        List.generate(cachedSigs.length, (i) => cachedSigs[i] == sigs[i]).every((ok) => ok);

    if (isPrefix) {
      final newLines = <String>[];
      for (var i = cachedSigs.length; i < sorted.length; i++) {
        newLines.add(fmtLine(i, sorted[i]));
      }
      result = await coach.extendDayTimeline(
        facts: _facts(),
        previous: cached,
        newEntries: newLines,
      );
    } else {
      // 3. First analysis today or logs were edited/deleted -> full analysis
      final lines = [for (var i = 0; i < sorted.length; i++) fmtLine(i, sorted[i])];
      result = await coach.analyzeDayTimeline(facts: _facts(), chronologicalEntries: lines);
    }

    if (result != null) {
      await db.setKv(
        'day_timeline_cache',
        jsonEncode({
          'day': todayKey,
          'sigs': sigs,
          'analysis': result.toJson(),
        }),
      );
    }
    return result;
  }

  /// Option 1: Look up nutrition for a dish by name using AI.
  Future<FoodItem?> lookupDishOnline(String dishName, String servingUnit) async {
    if (!coach.hasAi) return null;
    return coach.lookupDishNutrition(dishName: dishName, servingUnit: servingUnit);
  }

  /// Option 2: Parse a natural-language recipe, match ingredients against
  /// raw_foods.json locally, and estimate only missing ingredients via AI.
  Future<({double servings, String unit, List<({FoodItem food, double grams, bool estimated})> parts})?>
      parseRecipeFromText(String recipeText) async {
    if (!coach.hasAi) return null;
    final parsed = await coach.parseRecipeIngredients(recipeText: recipeText);
    if (parsed == null) return null;

    final rawSearch = FoodSearch(rawFoods);
    final matched = <({FoodItem? food, RecipeIngredientSpec spec})>[];
    final missingNames = <String>[];

    for (final ing in parsed.ingredients) {
      final m = rawSearch.search(ing.name, limit: 1, preferPrepared: false);
      if (m.isNotEmpty && m.first.score >= 0.65) {
        matched.add((food: m.first.food, spec: ing));
      } else {
        matched.add((food: null, spec: ing));
        missingNames.add(ing.name);
      }
    }

    Map<String, FoodItem> estimatedMap = const {};
    if (missingNames.isNotEmpty) {
      estimatedMap = await coach.estimateRawIngredients(missingNames) ?? const {};
    }

    final out = <({FoodItem food, double grams, bool estimated})>[];
    for (final item in matched) {
      if (item.food != null) {
        out.add((food: item.food!, grams: item.spec.grams, estimated: false));
      } else {
        final est = estimatedMap[item.spec.name.toLowerCase()];
        if (est != null) {
          out.add((food: est, grams: item.spec.grams, estimated: true));
        }
      }
    }
    if (out.isEmpty) return null;
    return (servings: parsed.servings, unit: parsed.unit, parts: out);
  }

  Future<FoodItem> _saveKnownFood(String name, String? variant, double kcal,
      {double protein = 0}) async {
    final full = variant == null ? name : '$name ($variant)';
    final f = FoodItem.custom(
        name: _niceName(full), kcal: kcal, protein: protein, tags: FoodTagger.guess(name, foodSearch));
    await db.upsertCustomFood(f);
    customFoods.add(f);
    _rebuildFoodIndex();
    return f;
  }

  Future<InputResult> _logFromAi(AiMeal ai, String? mealHint, String text, List<ChatTurn> hist) async {
    final picks = <_Pick>[];
    var unknown = <_Unknown>[];
    final notesOut = <String>[];
    for (final it in ai.items) {
      if (it.kcalStated != null) {
        final f = await _saveKnownFood(it.food, it.variant, it.kcalStated!);
        picks.add(_Pick(f, it.qty, it.phrase, meal: it.meal));
        notesOut.add('Saved "${f.name}" (${it.kcalStated!.round()} kcal a serving) to your food list.');
        continue;
      }
      FoodItem? f = it.listId == null ? null : _foodById(it.listId!);
      f ??= it.variant == null ? _foodById(it.food.trim().toLowerCase().replaceAll(' ', '_')) : null;
      if (f == null && it.variant == null) {
        final m = foodSearch.search(it.food, limit: 1);
        if (m.isNotEmpty && m.first.score >= 0.75) f = m.first.food;
      }
      if (f != null && it.variant == null) {
        picks.add(_Pick(f, it.qty, it.phrase, meal: it.meal));
      } else {
        unknown.add(_Unknown(_niceName(it.food), it.qty, variant: it.variant, meal: it.meal));
      }
    }
    // Foods the list does not have are estimated right away, in ONE AI call, so
    // logging a whole meal never turns into a question for every item.
    if (unknown.isNotEmpty && coach.hasAi) {
      busy = true;
      notifyListeners();
      List<AiEstimate?>? ests;
      try {
        ests = await coach.estimateFoods(unknown
            .map((u) => '${u.display}, eaten: ${fmtNum(u.qty)} serving(s); estimate ONE serving')
            .toList());
      } catch (_) {}
      busy = false;
      if (ests != null && ests.length == unknown.length) {
        final still = <_Unknown>[];
        for (var i = 0; i < unknown.length; i++) {
          final est = ests[i];
          if (est == null) {
            still.add(unknown[i]);
          } else {
            picks.add(_estPick(unknown[i], est));
          }
        }
        unknown = still;
      }
    }
    if (picks.isEmpty && unknown.isEmpty) return const InputResult(_noFoodMsg, 'app');
    return _logPicks(picks, ai.meal ?? mealHint ?? _mealFor(now),
        unknown: unknown, extraNotes: notesOut, userText: text, history: hist);
  }

  _Pick _estPick(_Unknown u, AiEstimate est) {
    final draft = FoodItem(
        id: 'est_${normalize(u.display).replaceAll(' ', '_')}',
        name: _niceName(u.display),
        unit: est.serving,
        kcal: est.kcal,
        protein: est.protein,
        tags: {...est.tags, ...FoodTagger.guess(u.name, foodSearch)}.toList());
    return _Pick(draft, u.qty, u.name, unc: est.unc, estimated: true, meal: u.meal);
  }

  /// The no-AI path, and the fallback when the AI does not answer.
  Future<InputResult> _logFromCode(MealParse mp, String text, List<ChatTurn> hist) async {
    if (mp.items.isEmpty) return const InputResult(_noFoodMsg, 'app');
    final picks = <_Pick>[];
    final unknown = <ParsedItem>[];
    final extraNotes = <String>[];
    var mentionedSpicy = false;
    for (final it in mp.items) {
      if (it.mentionedSpicy) mentionedSpicy = true;
      final pick = _pickFor(it, it.query);
      if (pick == null) {
        unknown.add(it);
      } else {
        picks.add(pick);
      }
    }
    if (mentionedSpicy) {
      extraNotes.add('"Spicy" alone does not change calories — let me know if it had extra oil or ghee.');
    }
    if (picks.isEmpty && unknown.isEmpty) return const InputResult(_noFoodMsg, 'app');
    return _logPicks(picks, mp.meal ?? _mealFor(now),
        unknown: unknown.map((u) => _Unknown(_niceName(u.query), u.qty)).toList(),
        extraNotes: extraNotes,
        userText: text,
        history: hist);
  }

  _Pick? _pickFor(ParsedItem it, String query) {
    final m = foodSearch.search(query, limit: 1);
    if (m.isEmpty || m.first.score < 0.6) return null;
    final food = m.first.food;
    var qty = it.qty;
    if (it.grams != null) {
      final ug = _unitGrams(food);
      qty = ug == null || ug <= 0 ? 1 : it.grams! / ug;
    }
    return _Pick(food, qty, it.query, modifiers: it.modifiers);
  }

  // ---------------------------------------------- foods not in the list
  String _askKcal() {
    final u = _pending!.queue.first;
    _pending!.stage = 'kcal';
    final many = u.qty == 1 ? '' : ' (you had ${fmtNum(u.qty)} servings)';
    var q = '"${u.display}" is not in my food list$many. Choose below: fill in its calories, or let me estimate.';
    if (!coach.hasAi) {
      q = '"${u.display}" is not in my food list$many. I cannot estimate without AI, so check the calories '
          'of ONE serving online and fill them in below.';
    }
    pendingQuestion = q;
    return q;
  }

  void _clearPending() {
    _pending = null;
    pendingQuestion = null;
  }

  static const _skipWords = {
    'skip', 'cancel', 'ignore', 'no', 'nope', 'nahi', 'nahin', 'never mind', 'nevermind',
    'not food', 'forget it',
  };
  static const _estimateWords = {
    'estimate', 'guess', 'not sure', 'dont know', 'don t know', 'no idea', 'you decide', 'idk',
    'i dont know', 'i don t know', 'you estimate', 'estimate it', 'estimate calorie',
    'estimate calories',
  };

  double? _kcalFrom(String n) {
    final rest = n
        .replaceAll(RegExp(r'\b(kcal|cal|cals|calories|calorie|around|about|approx|approximately|roughly|is|it|its|has|nearly|almost|k)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (!RegExp(r'^\d{1,4}(?:\.\d+)?$').hasMatch(rest)) return null;
    final v = double.parse(rest);
    return (v >= 1 && v <= 5000) ? v : null;
  }

  /// Handles the answer to the app's last question. Returns null when the
  /// message is something else, so it is processed as a normal message.
  Future<InputResult?> _handlePending(String text, List<ChatTurn> hist) async {
    final p = _pending;
    if (p == null) return null;
    final n = normalize(text);

    if (p.stage == 'clarify') {
      if (_skipWords.contains(n)) {
        _clearPending();
        return const InputResult('Okay, I did not log it. Tell me again when you are ready.', 'app');
      }
      if (text.contains('?')) {
        _clearPending();
        return null;
      }
      final q = pendingQuestion ?? '';
      final orig = p.orig;
      _clearPending();
      return _doLog('$orig. Question: $q Answer: $text', hist, mayAsk: false, fallbackText: orig);
    }

    if (p.stage == 'pick_option') {
      if (_skipWords.contains(n)) {
        _clearPending();
        return const InputResult('Okay, skipped it.', 'app');
      }
      final choice = int.tryParse(n);
      if (choice != null && choice >= 1 && choice <= p.options.length) {
        final chosen = p.options[choice - 1];
        final qty = p.optionQty;
        final meal = p.optionMeal ?? p.meal;
        final q = p.optionQuery;
        _clearPending();
        return _logPicks([_Pick(chosen, qty, q, meal: meal)], meal,
            userText: 'I ate ${fmtNum(qty)} ${chosen.name}', history: hist);
      }
      final wantsOnline = RegExp(
              r'\b(online|internet|search|look\s*up|lookup|fetch|none|neither|different)\b')
          .hasMatch(n);
      if (wantsOnline) {
        if (!coach.hasAi) {
          _clearPending();
          return const InputResult('AI is unavailable right now. Please add it from Custom Dishes.', 'app');
        }
        final qName = p.optionQuery;
        final qty = p.optionQty;
        final meal = p.optionMeal ?? p.meal;
        _clearPending();
        busy = true;
        notifyListeners();
        final lookedUp = await lookupDishOnline(qName, 'serving');
        busy = false;
        if (lookedUp == null) {
          return InputResult('Could not look up "$qName" right now. Try adding it from Custom Dishes.', 'app');
        }
        await saveCustomDish(lookedUp);
        return _logPicks(
          [_Pick(lookedUp, qty, qName, unc: 0.18, estimated: true, meal: meal)],
          meal,
          extraNotes: ['Looked up "${lookedUp.name}" (${lookedUp.kcal.round()} kcal per ${lookedUp.unit}) and saved it to your database.'],
          userText: 'I ate $qName',
          history: hist,
        );
      }
      // If user gave a calorie number, handle via kcal path; if they described
      // ingredients/recipe, parse recipe; otherwise treat their description as
      // a clarified dish name for online lookup (e.g. "Plain simple gulab jamun").
      if (_kcalFrom(n) == null) {
        final looksLikeRecipe = RegExp(
                r'\b(\d+\s*(?:g|gm|gms|grams|kg|ml|l|tbsp|tsp|cup|cups)|recipe|ingredients?|made\s+with|made\s+of)\b',
                caseSensitive: false)
            .hasMatch(text);
        if (!looksLikeRecipe) {
          if (!coach.hasAi) {
            _clearPending();
            return const InputResult('AI is unavailable right now. Please add it from Custom Dishes.', 'app');
          }
          final qName = p.optionQuery;
          final qty = p.optionQty;
          final meal = p.optionMeal ?? p.meal;
          final unitHint = RegExp(r'\bpieces?\b', caseSensitive: false).hasMatch('${p.orig} $text')
              ? '1 piece'
              : '1 serving';
          _clearPending();
          busy = true;
          notifyListeners();
          final lookedUp = await lookupDishOnline('$qName ($text)', unitHint);
          busy = false;
          if (lookedUp == null) {
            return InputResult('Could not look up "$qName" right now. Try adding it from Custom Dishes.', 'app');
          }
          await saveCustomDish(lookedUp);
          return _logPicks(
            [_Pick(lookedUp, qty, qName, unc: 0.18, estimated: true, meal: meal)],
            meal,
            extraNotes: ['Looked up "${lookedUp.name}" (${lookedUp.kcal.round()} kcal per ${lookedUp.unit}) and saved it to your database.'],
            userText: 'I ate $qName',
            history: hist,
          );
        }
      }
      // Fall through to missing_food for explicit calorie number or ingredient recipe
      final u = _Unknown(p.optionQuery, p.optionQty, meal: p.optionMeal);
      p.queue.add(u);
      p.stage = 'missing_food';
    }

    // stage == 'missing_food' or 'kcal'
    final u = p.queue.first;
    if (_skipWords.contains(n)) {
      p.queue.removeAt(0);
      return _nextUnknown(p, 'Okay, skipped it. To add it later, type for example: paneer roll = 450 kcal');
    }

    if (p.stage == 'missing_food') {
      final wantsOnline = RegExp(
              r'\b(yes|yeah|yep|ok|okay|sure|search|internet|online|look\s*up|lookup|fetch|find|google|check|do it|go ahead)\b')
          .hasMatch(n);
      if (wantsOnline) {
        if (!coach.hasAi) {
          return const InputResult('AI is unavailable right now. Please enter the calories (e.g. 380 kcal) or add it from Custom Dishes.', 'app');
        }
        busy = true;
        notifyListeners();
        final lookedUp = await lookupDishOnline(u.name, 'serving');
        busy = false;
        if (lookedUp == null) {
          return InputResult('Could not look up "${u.name}" right now. Try sharing its recipe/ingredients or calories (e.g. 350 kcal).', 'app');
        }
        await saveCustomDish(lookedUp);
        p.queue.removeAt(0);
        final res = await _logPicks(
          [_Pick(lookedUp, u.qty, u.name, unc: 0.18, estimated: true, meal: u.meal)],
          p.meal,
          extraNotes: ['Looked up "${lookedUp.name}" (${lookedUp.kcal.round()} kcal per ${lookedUp.unit}) and saved it to your database.'],
          userText: 'I ate ${u.display}',
          history: hist,
        );
        return _afterUnknown(p, res);
      }

      // Check if the user provided an explicit recipe/ingredients description.
      final kCheck = _kcalFrom(n);
      final looksLikeRecipe = RegExp(
              r'\b(\d+\s*(?:g|gm|gms|grams|kg|ml|l|tbsp|tsp|cup|cups)|recipe|ingredients?|made\s+with|made\s+of)\b',
              caseSensitive: false)
          .hasMatch(text);
      if (kCheck == null && coach.hasAi && looksLikeRecipe) {
        busy = true;
        notifyListeners();
        final parsed = await parseRecipeFromText(text);
        busy = false;
        if (parsed != null && parsed.parts.isNotEmpty) {
          double sum(double Function(FoodItem f) sel) {
            var tot = 0.0;
            for (final pt in parsed.parts) {
              tot += sel(pt.food) * (pt.grams / 100.0);
            }
            return tot / parsed.servings;
          }
          final dish = FoodItem(
            id: 'cu_${newId()}',
            sourceType: 'custom',
            category: 'cooked_dish',
            name: _niceName(u.name),
            unit: parsed.unit,
            kcal: sum((f) => f.kcal).roundToDouble(),
            protein: double.parse(sum((f) => f.protein).toStringAsFixed(1)),
            carbs: double.parse(sum((f) => f.carbs).toStringAsFixed(1)),
            fat: double.parse(sum((f) => f.fat).toStringAsFixed(1)),
            satFat: double.parse(sum((f) => f.satFat).toStringAsFixed(2)),
            sugar: double.parse(sum((f) => f.sugar).toStringAsFixed(1)),
            fiber: double.parse(sum((f) => f.fiber).toStringAsFixed(1)),
            sodium: double.parse(sum((f) => f.sodium).toStringAsFixed(1)),
            cholesterol: double.parse(sum((f) => f.cholesterol).toStringAsFixed(1)),
            iron: double.parse(sum((f) => f.iron).toStringAsFixed(2)),
            zinc: double.parse(sum((f) => f.zinc).toStringAsFixed(2)),
            tags: FoodTagger.guess(u.name, foodSearch),
            veg: parsed.parts.every((pt) => pt.food.veg),
            custom: true,
          );
          await saveCustomDish(dish);
          p.queue.removeAt(0);
          final res = await _logPicks(
            [_Pick(dish, u.qty, u.name, meal: u.meal)],
            p.meal,
            extraNotes: ['Built "${dish.name}" (${dish.kcal.round()} kcal per ${dish.unit}) from your recipe and saved it to your database.'],
            userText: 'I ate ${u.display}',
            history: hist,
          );
          return _afterUnknown(p, res);
        }
      }
    }

    final k = _kcalFrom(n);
    if (k != null) {
      p.queue.removeAt(0);
      final prot = _fillProtein;
      _fillProtein = 0;
      final f = await _saveKnownFood(u.name, u.variant, k, protein: prot);
      final res = await _logPicks([_Pick(f, u.qty, u.name, meal: u.meal)], p.meal,
          extraNotes: ['Saved "${f.name}" (${k.round()} kcal a serving) to your food list, so I know it next time.'],
          userText: 'I ate ${u.display}',
          history: hist);
      return _afterUnknown(p, res);
    }

    if (_estimateWords.contains(n) || n.contains('estimate')) {
      AiEstimate? est;
      if (coach.hasAi) {
        busy = true;
        notifyListeners();
        try {
          est = await coach.estimateFood(
              name: u.name,
              variant: u.variant,
              servingHint: 'one normal serving as usually eaten (a bowl, plate, cup or piece)');
        } catch (_) {}
        busy = false;
      }
      if (est == null) {
        final q =
            'I cannot estimate "${u.display}" right now. Please check the calories of ONE serving online and send me the number. '
            'Send "skip" to leave it out.';
        pendingQuestion = q;
        return InputResult(q, 'app');
      }
      p.queue.removeAt(0);
      final pick = _estPick(u, est);
      final draft = pick.food;
      final pct = (est.unc * 100).round();
      final res = await _logPicks(
          [pick], p.meal,
          extraNotes: [
            'Estimated "${draft.name}" at about ${est.kcal.round()} kcal for ${est.serving}. '
                'It could be off by about $pct%. I did not save it to your food list. '
                'If you learn the real calories, type: ${u.name} = 300 kcal'
          ],
          userText: 'I ate ${u.display}',
          history: hist);
      return _afterUnknown(p, res);
    }

    _clearPending();
    return null;
  }

  InputResult _afterUnknown(_Pending p, InputResult res) {
    if (p.queue.isNotEmpty) {
      return InputResult('${res.reply}\n\n${_askKcal()}', res.source, logged: res.logged);
    }
    _clearPending();
    return res;
  }

  InputResult _nextUnknown(_Pending p, String lead) {
    if (p.queue.isNotEmpty) {
      return InputResult('$lead\n\n${_askKcal()}', 'app');
    }
    _clearPending();
    return InputResult(lead, 'app');
  }

  String _niceName(String s) {
    final t = s.replaceAll('_', ' ').trim();
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }

  bool _looksLikeFood(String text) {
    if (text.contains('?')) return false;
    if (RegExp(r'^\s*(should|can|could|what|which|how|is|are|do|does|why|will|tell|suggest|give)\b', caseSensitive: false).hasMatch(text)) return false;
    if (text.trim().split(RegExp(r'\s+')).length > 14) return false;
    return foodSearch.findMentioned(text).isNotEmpty;
  }

  /// From the "+" sheet: log a food the user picked from the list.
  Future<InputResult> addFoodDirect(
    FoodItem f,
    double qty,
    String meal, {
    FoodModifiers? modifiers,
  }) async {
    now = DateTime.now();
    if (modifiers != null) {
      await recordModifierChoice(f.id, modifiers);
    }
    final hist = _turns(6);
    final desc = modifiers?.describe(food: f) ?? '';
    final note = desc.isEmpty ? f.name : '${f.name} ($desc)';
    final res = await _logPicks(
      [_Pick(f, qty, f.name, modifiers: modifiers)],
      meal,
      userText: 'I ate ${fmtNum(qty)} $note',
      history: hist,
    );
    await _say(res.reply, res.source);
    await refresh();
    return res;
  }

  /// A food that is not in the list, with calories typed by the user.
  Future<InputResult> addCustomAndLog({
    required String name,
    required double kcalPerServing,
    double protein = 0,
    String quality = 'ok',
    double qty = 1,
    String? meal,
  }) async {
    now = DateTime.now();
    final tags = quality == 'good' ? ['whole'] : (quality == 'bad' ? ['junk'] : <String>[]);
    final f = FoodItem.custom(name: name, kcal: kcalPerServing, protein: protein, tags: tags);
    await db.upsertCustomFood(f);
    customFoods.add(f);
    _rebuildFoodIndex();
    final hist = _turns(6);
    final res = await _logPicks([_Pick(f, qty, name)], meal ?? _mealFor(now),
        userText: 'I ate $name', history: hist);
    await _say(res.reply, res.source);
    await refresh();
    return res;
  }

  /// The user corrects one food inside a logged meal. An estimated food that
  /// gets real numbers is also saved to the food list for next time.
  Future<void> updatePart(LogEntry e, int index, double kcal, double protein) async {
    if (index < 0 || index >= e.parts.length) return;
    final old = e.parts[index];
    var foodId = old.foodId;
    if (old.estimated) {
      final q = old.qty <= 0 ? 1.0 : old.qty;
      final f = await _saveKnownFood(old.name, null, kcal / q, protein: protein / q);
      foodId = f.id;
    }
    final parts = [...e.parts];
    parts[index] = old.copyWith(kcal: kcal, protein: protein, foodId: foodId, estimated: false, unc: 0.10);
    final upd = LogEntry.fromParts(
        id: e.id, time: e.time, meal: e.meal, parts: parts, promiseId: e.promiseId);
    await db.insertLog(upd);
    await refresh();
  }

  /// Updates only the quantity and meal timing (breakfast | lunch | snack | dinner)
  /// of a logged dish, scaling its saved nutrition snapshot proportionally.
  Future<void> updatePartQuantityAndMeal(
    LogEntry e,
    int index,
    double newQty,
    String newMeal,
  ) async {
    if (index < 0 || index >= e.parts.length || newQty <= 0) return;
    final updatedPart = e.parts[index].scaledToQty(newQty);
    final normalizedMeal = const {'breakfast', 'lunch', 'snack', 'dinner'}.contains(newMeal)
        ? newMeal
        : e.meal;

    DateTime timeForMeal(DateTime orig, String meal) {
      if (meal == e.meal) return orig;
      if (sameDay(orig, DateTime.now()) && meal == _mealFor(DateTime.now())) {
        return DateTime.now();
      }
      final h = const {'breakfast': 8, 'lunch': 13, 'snack': 17, 'dinner': 20}[meal] ?? orig.hour;
      return DateTime(orig.year, orig.month, orig.day, h);
    }

    if (normalizedMeal == e.meal) {
      final parts = [...e.parts];
      parts[index] = updatedPart;
      final upd = LogEntry.fromParts(
        id: e.id,
        time: e.time,
        meal: e.meal,
        parts: parts,
        promiseId: e.promiseId,
      );
      await db.insertLog(upd);
    } else if (e.parts.length <= 1) {
      final upd = LogEntry.fromParts(
        id: e.id,
        time: timeForMeal(e.time, normalizedMeal),
        meal: normalizedMeal,
        parts: [updatedPart],
        promiseId: e.promiseId,
      );
      await db.insertLog(upd);
    } else {
      final remaining = [...e.parts]..removeAt(index);
      final updOrig = LogEntry.fromParts(
        id: e.id,
        time: e.time,
        meal: e.meal,
        parts: remaining,
        promiseId: e.promiseId,
      );
      await db.insertLog(updOrig);
      final moved = LogEntry.fromParts(
        id: newId(),
        time: timeForMeal(e.time, normalizedMeal),
        meal: normalizedMeal,
        parts: [updatedPart],
        promiseId: e.promiseId,
      );
      await db.insertLog(moved);
    }
    await refresh();
  }

  Future<void> deleteLog(LogEntry e) async {
    await db.deleteLog(e.id);
    if (e.promiseId != null) {
      final p = _promiseById(e.promiseId);
      if (p != null) {
        final idx = p.breaks.lastIndexWhere((b) => sameDay(b, e.time));
        if (idx >= 0) {
          final nb = [...p.breaks]..removeAt(idx);
          await db.upsertPromise(p.copyWith(breaks: nb));
        }
      }
    }
    await refresh();
  }

  // --------------------------------------------------------------- promises
  Future<void> addPromise({
    required String food,
    List<String> aliases = const [],
    List<String> tags = const [],
    required int days,
    String reason = '',
    String breakRule = 'keepDeadline',
  }) async {
    final p = Promise(
      id: newId(),
      food: food.trim(),
      aliases: aliases,
      tags: tags,
      startDate: dayStart(DateTime.now()),
      durationDays: days,
      reason: reason.trim(),
      breakRule: breakRule,
    );
    await db.upsertPromise(p);
    await refresh();
    await rescheduleReminders();
  }

  Future<void> abandonPromise(Promise p) async {
    await db.upsertPromise(p.copyWith(status: 'abandoned'));
    await refresh();
  }

  Future<void> deletePromise(Promise p) async {
    await db.deletePromise(p.id);
    await refresh();
  }

  /// "I slipped" button on a promise card.
  Future<InputResult> manualBreak(Promise p) async {
    now = DateTime.now();
    final hist = _turns(6);
    await _recordBreak(p);
    await _loadToday();
    final res = await _breakPushback(_promiseById(p.id) ?? p, 'I slipped on my ${p.food} promise', hist);
    await _say(res.reply, res.source);
    await refresh();
    return res;
  }

  Future<void> manualResist(Promise p) async {
    await _recordResist(p);
    await _say(
        'Cravings resisted on "${p.food}": ${p.resistCount + 1}. Day ${p.dayNumber(DateTime.now())} of ${p.durationDays}. Keep going.',
        'app');
    await refresh();
  }

  Future<InputResult> _breakPushback(Promise p, String userText, List<ChatTurn> hist) async {
    final swaps = swapFinder.find(p.food, tags: p.tags.toSet(), vegetarian: profile!.vegetarian);
    final offline = OfflineCoach.promiseBroken(name: profile!.name, promise: p, now: now, swaps: swaps);
    busy = true;
    notifyListeners();
    final r = await coach.ask(
      facts: _facts(swaps: swaps),
      situation:
          'The user admits they broke their promise "no ${p.food}". Break count is now ${p.breakCount}. Be firm and honest, no shaming, give a plan for the next craving.',
      userMessage: userText,
      history: hist,
      offline: offline,
    );
    busy = false;
    return InputResult('PROMISE BROKEN: ${p.food} (break #${p.breakCount}). ${r.text}', r.source);
  }

  // ---------------------------------------------------------- chat input
  /// The one entry point for the message bar on the dashboard.
  Future<InputResult> processMessage(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || profile == null) return const InputResult('', 'app');
    now = DateTime.now();
    final hist = _turns(6);
    await _userSays(text);
    InputResult res;
    try {
      final answer = await _handlePending(text, hist);
      if (answer != null) {
        res = answer;
      } else {
      final done = (!text.contains('?') && HomeExercises.mentions(text))
          ? HomeExercises.parse(text, profile!.weightKg)
          : const <DoneExercise>[];
      if (done.isNotEmpty) {
        res = await _doHomeExercise(done);
      } else {
      final intent = IntentParser.parse(text);
      switch (intent.type) {
        case IntentType.logFood:
          res = await _doLog(text, hist);
          break;
        case IntentType.customFood:
          res = await _doCustomFromChat(intent, text, hist);
          break;
        case IntentType.craving:
          res = await _doCraving(text, hist);
          break;
        case IntentType.resisted:
          res = await _doResisted();
          break;
        case IntentType.slipped:
          res = await _doSlipped(text, hist);
          break;
        case IntentType.remember:
          res = await _doRemember(intent.payload);
          break;
        case IntentType.weight:
          res = await _doWeight(intent.number!);
          break;
        case IntentType.exercise:
          res = await _doExercise(intent);
          break;
        case IntentType.foodGuide:
          res = await _doFoodGuide();
          break;
        case IntentType.chat:
          res = _looksLikeFood(text) ? await _doLog(text, hist) : await _doChat(text, hist);
          break;
      }
      }
      }
    } catch (e) {
      busy = false;
      res = InputResult('Something went wrong ($e). Your data is safe, please try again.', 'app');
    }
    if (res.reply.isNotEmpty) await _say(res.reply, res.source);
    await refresh();
    return res;
  }

  Future<InputResult> _doCustomFromChat(ChatIntent i, String text, List<ChatTurn> hist) async {
    final m = foodSearch.search(i.payload, limit: 1);
    final tags = (m.isNotEmpty && m.first.score >= 0.5) ? m.first.food.tags : <String>[];
    final f = FoodItem.custom(name: i.payload, kcal: i.number!, tags: tags);
    await db.upsertCustomFood(f);
    customFoods.add(f);
    _rebuildFoodIndex();
    return _logPicks([_Pick(f, i.qty ?? 1, i.payload)], _mealFor(now), userText: text, history: hist);
  }

  Future<InputResult> _doCraving(String text, List<ChatTurn> hist) async {
    final mentioned = foodSearch.findMentioned(text);
    final names = <String>[text, ...mentioned.expand((f) => f.phrases)];
    final tags = mentioned.expand((f) => f.tags).toSet();
    final pm = PromiseMatcher.firstMatch(names: names, tags: tags, promises: promises, now: now);
    _lastCravingPromiseId = pm?.id;
    final swaps = swapFinder.find('$text ${mentioned.map((f) => f.name).join(' ')}',
        tags: tags, vegetarian: profile!.vegetarian);
    final offline = OfflineCoach.craving(
      name: profile!.name,
      craving: text,
      promise: pm,
      now: now,
      remaining: remaining,
      swaps: swaps,
      why: profile!.why,
    );
    final situation = pm != null
        ? 'The user feels a craving ("$text") that matches their ACTIVE PROMISE "no ${pm.food}" (day ${pm.dayNumber(now)} of ${pm.durationDays}, break count ${pm.breakCount}). Stop them, firmly and kindly. Cite the day, the break count and their own reason, then offer alternatives.'
        : 'The user feels a craving ("$text"). No promise is attached. Help them decide on purpose using the remaining calories, and offer alternatives.';
    busy = true;
    notifyListeners();
    final r = await coach.ask(
      facts: _facts(swaps: swaps),
      situation: situation,
      userMessage: text,
      history: hist,
      offline: offline,
    );
    busy = false;
    var watchNote = '';
    if (mentioned.isNotEmpty) {
      final f = mentioned.first;
      await _ensureRatings([f]);
      final week = await _weekLogs();
      watchNote = FoodWatch.onCraving(_risk(f), FoodWatch.count(week, f.id), profile!.goal);
    }
    return InputResult(watchNote.isEmpty ? r.text : '$watchNote\n\n${r.text}', r.source);
  }

  Future<InputResult> _doResisted() async {
    final p = _promiseById(_lastCravingPromiseId);
    if (p != null && p.isInEffect(now)) {
      await _recordResist(p);
      final u = _promiseById(p.id)!;
      return InputResult(
          'That is ${u.resistCount} cravings resisted on "no ${u.food}". Day ${u.dayNumber(now)} of ${u.durationDays}, ${u.daysLeft(now)} to go. This is how discipline is built.',
          'app');
    }
    return const InputResult(
        'Good. Every craving you ride out makes the next one weaker. Keep going.', 'app');
  }

  Future<InputResult> _doSlipped(String text, List<ChatTurn> hist) async {
    var p = _promiseById(_lastCravingPromiseId);
    if (p == null || !p.isInEffect(now)) {
      final act = activePromises;
      if (act.length == 1) {
        p = act.first;
      } else {
        return const InputResult(
            'Which promise did you break? Open the Promises tab and tap "I slipped" on it, so the count is right.',
            'app');
      }
    }
    await _recordBreak(p);
    await _loadToday();
    return _breakPushback(_promiseById(p.id) ?? p, text, hist);
  }

  Future<InputResult> _doRemember(String what) async {
    final line = '- ${dayKey(now)}: $what';
    await saveNotes(notes.trim().isEmpty ? line : '${notes.trim()}\n$line');
    return const InputResult('Noted. I will use that in my advice.', 'app');
  }

  Future<InputResult> _doWeight(double kg) async {
    final prev = weights.isEmpty ? null : weights.last.kg;
    await logWeight(kg);
    final p = profile!;
    final toGo = (kg - p.targetWeightKg).abs();
    final b = StringBuffer('Weight logged: ${fmtNum(kg, 1)} kg.');
    if (prev != null && prev != kg) {
      final diff = kg - prev;
      b.write(' ${diff < 0 ? 'Down' : 'Up'} ${fmtNum(diff.abs(), 1)} kg since the last entry.');
    }
    b.write(' ${fmtNum(toGo, 1)} kg to your target of ${fmtNum(p.targetWeightKg, 1)} kg.');
    b.write(' Your calorie target is now ${calTarget.round()} kcal.');
    return InputResult(b.toString(), 'app');
  }

  Future<void> logWeight(double kg) async {
    await db.upsertWeight(WeightEntry(day: dayStart(DateTime.now()), kg: kg));
    weights = await db.allWeights();
    profile = profile!.copyWith(weightKg: kg);
    await db.saveProfile(profile!);
    targets = NutritionCalc.targets(profile!);
    notifyListeners();
  }

  Future<InputResult> _doHomeExercise(List<DoneExercise> done) async {
    var total = 0.0;
    for (final d in done) {
      final ex = d.ex;
      final minutes = ex.unit == 'reps'
          ? d.amount * ex.secondsPerRep / 60
          : (ex.unit == 'seconds' ? d.amount / 60 : d.amount);
      await db.insertExercise(ExerciseEntry(
          id: newId(), time: DateTime.now(), name: d.text, minutes: minutes, kcal: d.kcal));
      total += d.kcal;
    }
    await _loadToday();
    final b = StringBuffer(
        'Counted: ${done.map((d) => '${d.text} (about ${d.kcal.round()} kcal)').join(', ')}. '
        'Total about ${total.round()} kcal burned.');
    if (total < 40) {
      b.write(' Honest note: that is a small burn. A 10 minute brisk walk burns more. It still counts, keep going.');
    }
    b.write('\n${_todayLine()}');
    final rep = todayReport;
    if (rep.hasData) b.write('\nIf the day ended now: ${rep.headline(past: false)} (estimate).');
    final comp = compensationText();
    if (comp.isNotEmpty) {
      b.write('\n\n$comp');
    } else if (todayLogs.isNotEmpty) {
      b.write('\nYou are back within your plan for today.');
    }
    return InputResult(b.toString(), 'app');
  }

  Future<InputResult> _doExercise(ChatIntent i) async {
    final text = i.payload.toLowerCase();
    final minutes = i.number ?? 0;
    if (minutes <= 0) {
      return const InputResult('How long was it? For example "gym 45 min".', 'app');
    }
    if (text.contains('walk') && !text.contains('gym')) {
      return const InputResult(
          'Walking is already counted from your step counter, so I will not add it twice.', 'app');
    }
    final kcal = NutritionCalc.exerciseKcal(
        NutritionCalc.metFor(text), profile!.weightKg, minutes);
    final e = ExerciseEntry(
        id: newId(),
        time: DateTime.now(),
        name: i.payload.length > 40 ? i.payload.substring(0, 40) : i.payload,
        minutes: minutes,
        kcal: kcal);
    await db.insertExercise(e);
    await _loadToday();
    return InputResult(
        'Logged ${minutes.round()} min of exercise, about ${kcal.round()} kcal burned. '
        'It is added to today\'s burn. ${_todayLine()}',
        'app');
  }

  // ------------------------------------------------- the coach can act on data
  static const String _agentTools = '''
TOOLS: you are built inside the app and can change the app's database directly. To do it, end your reply with ONE last line, exactly:
ACTION {"type":"log_food","meal":"breakfast|lunch|snack|dinner","description":"2 roti and paneer bhurji"}
or ACTION {"type":"update_log_nutrition","entry_id":"<id>","kcal":280,"protein":14,"carbs":12,"fat":18,"sat_fat":6,"sugar":5.0,"fiber":4,"sodium":400,"cholesterol":0,"quality":"good|ok|bad","reason":"<short fact>"}
or ACTION {"type":"revoke_promise_break","promise_id":"<id>","reason":"<short>"}
or ACTION {"type":"delete_log","entry_id":"<id>","reason":"<short>"}

Rules:
- log_food: Use when the user asks you to log or add a food/drink from chat (or references a food from earlier in chat).
- update_log_nutrition: Use ONLY when the user gives a verifiable PREPARATION or PORTION FACT showing the logged entry's database numbers are inaccurate (for example: homemade Kadhai Paneer with no added sugar instead of 17g restaurant sugar, cooked with 1 tsp oil instead of butter, or half a bowl instead of full). NEVER reduce calories/sugar just because the user insists, argues, or wants a better score (for example claiming honey has 0 sugar, samosa is 50 kcal, or fried food is healthy). If facts do not support a change, refuse firmly with nutrition science and do NOT output ACTION.
- revoke_promise_break / delete_log: Use ONLY when the person gives a believable FACT showing the app got it wrong (homemade, matched by mistake, logged by mistake, did not eat). NEVER erase a real slip.
- If their claim is doubtful or contradicts what they said earlier, ask ONE short question first and do not act yet. At most one ACTION per reply. Never write ACTION anywhere except that last line. Use only ids from "APP DATA YOU CAN CHANGE".''';

  /// The data the coach may change (promise breaks and entries of the last two
  /// days). Empty when there is nothing to change, so no tokens are spent.
  Future<String> _agentContext(String text) async {
    final cutoff = addDays(dayStart(now), -1);
    final recent = promises.where((p) => p.breaks.any((b) => !b.isBefore(cutoff))).toList();
    final low = text.toLowerCase();
    final wantsChange = RegExp(
            r"\b(remove|delete|undo|wrong|mistake|mistakenly|didn.?t eat|did not eat|not eat|galat|hata|log|add|reevaluat|re-evaluat|recalculat|adjust|fix|update|sugar|calori|protein|fat|homemade|home made)\b")
        .hasMatch(low);
    if (recent.isEmpty && !wantsChange) return '';
    final entries = (await _weekLogs()).where((l) => !l.time.isBefore(cutoff)).toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    final b = StringBuffer('APP DATA YOU CAN CHANGE (last 2 days)\n');
    for (final p in recent) {
      final when = p.breaks.where((x) => !x.isBefore(cutoff)).map((x) => '${fmtDate(x)} ${fmtTime(x)}').join(', ');
      b.writeln('Promise id=${p.id} "${p.food}" (no ${[p.food, ...p.aliases].join(' / ')}), ${p.breakCount} break(s) in total, recent break at: $when.');
    }
    for (final e in entries.take(12)) {
      b.writeln(
          'Entry id=${e.id} ${fmtDate(e.time)} ${e.meal}: ${e.name} '
          '(${e.kcal.round()} kcal | P:${fmtNum(e.protein, 1)}g | C:${fmtNum(e.carbs, 1)}g | F:${fmtNum(e.fat, 1)}g | '
          'SatFat:${fmtNum(e.satFat, 1)}g | Sugar:${fmtNum(e.sugar, 1)}g | Fiber:${fmtNum(e.fiber, 1)}g | '
          'Na:${e.sodium.round()}mg | Chol:${e.cholesterol.round()}mg | quality:${e.quality})'
          '${e.promiseId == null ? '' : ' [broke promise id=${e.promiseId}]'}');
    }
    return b.toString();
  }

  static final _actionRe = RegExp(r'`*\s*ACTION\s*(\{[^\n]*\})\s*`*\s*$', multiLine: true);

  /// Runs the coach's ACTION line, if any, and returns the reply without it.
  /// Code checks everything; the coach only proposes.
  Future<String> _runAgentAction(String text, {required bool allowed}) async {
    final ms = _actionRe.allMatches(text).toList();
    final clean = text.replaceAll(_actionRe, '').trim();
    if (ms.isEmpty || !allowed) return clean;
    String? note;
    try {
      final j = jsonDecode(ms.last.group(1)!) as Map<String, dynamic>;
      final reason = (j['reason'] ?? '').toString();
      final type = j['type']?.toString();
      if (type == 'revoke_promise_break') {
        note = await _revokeBreak(j['promise_id']?.toString(), reason);
      } else if (type == 'delete_log') {
        note = await _deleteLogById(j['entry_id']?.toString(), reason);
      } else if (type == 'update_log_nutrition') {
        note = await _updateLogNutrition(j);
      } else if (type == 'log_food') {
        final desc = (j['description'] ?? '').toString().trim();
        final meal = j['meal']?.toString();
        if (desc.isNotEmpty) {
          final prefix = (meal != null && {'breakfast', 'lunch', 'snack', 'dinner'}.contains(meal))
              ? 'for $meal I ate $desc'
              : 'I ate $desc';
          final r = await _doLog(prefix, _turns(4), mayAsk: true, fallbackText: prefix);
          if (_pending != null && r.reply.isNotEmpty) {
            return r.reply;
          }
          if (r.reply.isNotEmpty) note = r.reply;
        }
      }
    } catch (_) {}
    return note == null ? clean : '$clean\n\n$note';
  }

  Future<String?> _updateLogNutrition(Map<String, dynamic> j) async {
    final entryId = j['entry_id']?.toString();
    if (entryId == null) return null;
    final cutoff = addDays(dayStart(now), -1);
    LogEntry? e;
    for (final l in await _weekLogs()) {
      if (l.id == entryId && !l.time.isBefore(cutoff)) e = l;
    }
    if (e == null) return null;

    double pickNum(String k, double cur, double minV, double maxV) {
      final v = j[k];
      if (v is! num) return cur;
      return v.toDouble().clamp(minV, maxV).toDouble();
    }

    // Physiological & anti-manipulation bounds: kcal cannot drop below 40% of DB value
    // unless reason explicitly mentions a smaller portion.
    final reason = (j['reason'] ?? '').toString().trim();
    final isPortion = RegExp(r'\b(half|quarter|less|smaller|partial|spoon|bite)\b', caseSensitive: false).hasMatch(reason);
    final minKcal = isPortion ? 10.0 : (e.kcal * 0.40).clamp(10.0, 2000.0);
    final maxKcal = (e.kcal * 1.80).clamp(100.0, 3500.0);

    final newKcal = pickNum('kcal', e.kcal, minKcal, maxKcal);
    final newProt = pickNum('protein', e.protein, 0, 200);
    final newCarbs = pickNum('carbs', e.carbs, 0, 400);
    final newFat = pickNum('fat', e.fat, 0, 200);
    final newSf = pickNum('sat_fat', e.satFat, 0, newFat);
    final newSugar = pickNum('sugar', e.sugar, 0, newCarbs + 2);
    final newFiber = pickNum('fiber', e.fiber, 0, 80);
    final newNa = pickNum('sodium', e.sodium, 0, 5000);
    final newChol = pickNum('cholesterol', e.cholesterol, 0, 1500);
    final rawQ = (j['quality'] ?? e.quality).toString();
    final newQ = {'good', 'ok', 'bad'}.contains(rawQ) ? rawQ : e.quality;

    final updated = LogEntry(
      id: e.id,
      time: e.time,
      meal: e.meal,
      name: e.name,
      qty: e.qty,
      unit: e.unit,
      kcal: newKcal,
      protein: newProt,
      carbs: newCarbs,
      fat: newFat,
      satFat: newSf,
      sugar: newSugar,
      fiber: newFiber,
      sodium: newNa,
      cholesterol: newChol,
      iron: e.iron,
      zinc: e.zinc,
      foodId: e.foodId,
      promiseId: e.promiseId,
      quality: newQ,
      estimated: true,
      unc: 0.15,
      parts: const [],
    );
    await db.insertLog(updated);
    return 'Updated "${e.name}" in your log: ${newKcal.round()} kcal, P ${fmtNum(newProt, 1)}g, C ${fmtNum(newCarbs, 1)}g, F ${fmtNum(newFat, 1)}g, Sugar ${fmtNum(newSugar, 1)}g${reason.isEmpty ? '' : ' ($reason)'}.';
  }

  /// At most 2 removals per promise in 7 days, so the coach cannot be talked
  /// into erasing slips again and again.
  Future<bool> _quotaUsed(String promiseId) async {
    final week = DateTime.now().millisecondsSinceEpoch - 7 * 24 * 3600 * 1000;
    try {
      final raw = await db.getKv('revokes');
      if (raw == null) return false;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final l = ((m[promiseId] ?? const []) as List).map((e) => (e as num).toInt()).where((t) => t > week);
      return l.length >= 2;
    } catch (_) {
      return false;
    }
  }

  Future<void> _noteRevoke(String promiseId, String reason) async {
    try {
      final raw = await db.getKv('revokes');
      final m = raw == null ? <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>;
      final l = [...((m[promiseId] ?? const []) as List)];
      l.add(DateTime.now().millisecondsSinceEpoch);
      m[promiseId] = l;
      await db.setKv('revokes', jsonEncode(m));
    } catch (_) {}
  }

  LogEntry _withoutPromise(LogEntry e) => LogEntry(
        id: e.id,
        time: e.time,
        meal: e.meal,
        name: e.name,
        qty: e.qty,
        unit: e.unit,
        kcal: e.kcal,
        protein: e.protein,
        carbs: e.carbs,
        fat: e.fat,
        foodId: e.foodId,
        promiseId: null,
        quality: e.quality,
        estimated: e.estimated,
        unc: e.unc,
        parts: e.parts,
      );

  Future<String?> _revokeBreak(String? promiseId, String reason) async {
    final p = _promiseById(promiseId);
    if (p == null) return null;
    final cutoff = addDays(dayStart(now), -1);
    final idx = p.breaks.lastIndexWhere((b) => !b.isBefore(cutoff));
    if (idx < 0) return null;
    if (await _quotaUsed(p.id)) {
      return 'I did not change anything: 2 breaks on this promise were already removed this week. The mark stays.';
    }
    final bd = p.breaks[idx];
    final nb = [...p.breaks]..removeAt(idx);
    await db.upsertPromise(p.copyWith(breaks: nb));
    for (final e in await _weekLogs()) {
      if (e.promiseId == p.id && sameDay(e.time, bd)) {
        await db.insertLog(_withoutPromise(e));
        break;
      }
    }
    await _noteRevoke(p.id, reason);
    await refresh();
    final np = _promiseById(p.id);
    return 'Done: I removed that break from "${p.food}". It now shows ${np?.breakCount ?? nb.length} break(s), day ${np?.dayNumber(now) ?? '-'} of ${p.durationDays}.';
  }

  Future<String?> _deleteLogById(String? entryId, String reason) async {
    if (entryId == null) return null;
    final cutoff = addDays(dayStart(now), -1);
    LogEntry? e;
    for (final l in await _weekLogs()) {
      if (l.id == entryId && !l.time.isBefore(cutoff)) e = l;
    }
    if (e == null) return null;
    if (e.promiseId != null) {
      if (await _quotaUsed(e.promiseId!)) {
        return 'I did not change anything: 2 breaks on this promise were already removed this week. The entry and the mark stay.';
      }
      await _noteRevoke(e.promiseId!, reason);
    }
    await deleteLog(e);
    return 'Done: I removed "${e.name}" (${e.kcal.round()} kcal) from your log.';
  }

  Future<InputResult> _doChat(String text, List<ChatTurn> hist) async {
    final al = alerts;
    final asksFormula = RegExp(
            r'formula|goal.?based|how (is|are|was|were|did) .*(calculat|decid|set|work out|come)|why .*(target|calorie|protein|step goal)')
        .hasMatch(text.toLowerCase());
    final swaps = swapFinder.find(text, vegetarian: profile!.vegetarian);
    final todayLogSummary = todayLogs.isEmpty
        ? 'Nothing logged yet (${totals.kcal.round()} kcal).'
        : '${todayLogs.map((l) => '${l.name} (${l.kcal.round()} kcal)').join(', ')} — total ${totals.kcal.round()} kcal.';
    final promiseSummary = activePromises.map((pr) => 'no ${pr.food}').join(', ');
    final offline = OfflineCoach.generic(
        name: profile!.name,
        remaining: remaining,
        alerts: al,
        swaps: swaps,
        why: profile!.why,
        todayLog: todayLogSummary,
        promiseNote: promiseSummary);
    if (asksFormula && !coach.hasAi) {
      return InputResult(FormulaFacts.fallback(profile!, targets!, plan, settings.stepTarget), 'app');
    }
    final agent = coach.hasAi ? await _agentContext(text) : '';
    busy = true;
    notifyListeners();
    final r = await coach.ask(
      facts: '${asksFormula ? '${_facts(swaps: swaps)}\n${formulaFacts()}' : _facts(swaps: swaps)}${agent.isEmpty ? '' : '\n$agent'}',
      situation: (agent.isEmpty ? '' : '$_agentTools\n') + (asksFormula
          ? 'The user asks about the Goal-based formula or how their numbers were set. Explain and answer their exact doubt using ONLY the GOAL-BASED FORMULA details in FACTS, with the real numbers, simply and clearly.'
          : al.isEmpty
          ? 'General conversation or question. Answer directly first.'
          : 'General conversation. Active alerts: ${al.take(3).map((a) => a.title).join('; ')}. Mention the most important one if relevant.'),
      userMessage: text,
      history: hist,
      offline: offline,
    );
    busy = false;
    final out = await _runAgentAction(r.text, allowed: agent.isNotEmpty && r.source != 'offline');
    return InputResult(out, r.source);
  }

  // ---------------------------------------------------------- data tools
  Future<String> exportJson() async =>
      const JsonEncoder.withIndent('  ').convert(await db.exportAll(notes: notes));

  Future<void> wipeAll() async {
    await db.wipe();
    await notifier.cancelAll();
    await prefs.remove('health_on');
    profile = null;
    targets = null;
    plan = PlanBuilder.neutral;
    settings = const AppSettings();
    notes = '';
    todayLogs = [];
    todayExercises = [];
    todaySteps = null;
    promises = [];
    chat = [];
    verdicts = [];
    weights = [];
    history = [];
    customFoods = [];
    _rebuildFoodIndex();
    stepsAllowed = false;
    notifyListeners();
  }
}
