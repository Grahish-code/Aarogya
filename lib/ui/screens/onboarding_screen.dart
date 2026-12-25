import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../core/dates.dart';
import '../../core/text_utils.dart';
import '../../logic/nutrition_calc.dart';
import '../../models/user_profile.dart';
import '../../services/ai_providers.dart';
import '../../services/coach_service.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'progress_screen.dart';
import 'settings_screen.dart';

const int _kMaxGoalChars = 60;

int _nonSpaceCount(String text) => text.replaceAll(RegExp(r'\s+'), '').length;

class _MaxNonSpaceLengthFormatter extends TextInputFormatter {
  final int maxChars;
  const _MaxNonSpaceLengthFormatter(this.maxChars);

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (_nonSpaceCount(newValue.text) <= maxChars) return newValue;
    final buf = StringBuffer();
    var count = 0;
    for (final rune in newValue.text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isNotEmpty) {
        if (count >= maxChars) break;
        count++;
      }
      buf.write(ch);
    }
    final clamped = buf.toString();
    return TextEditingValue(
      text: clamped,
      selection: TextSelection.collapsed(offset: clamped.length),
    );
  }
}

class _DobInputFormatter extends TextInputFormatter {
  const _DobInputFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final oldText = oldValue.text;
    final newText = newValue.text;

    // Handle backspace cleanly when deleting a trailing slash
    if (newText.length < oldText.length) {
      var digits = newText.replaceAll(RegExp(r'\D'), '');
      if (oldText.endsWith('/') && newText == oldText.substring(0, oldText.length - 1) && digits.isNotEmpty) {
        digits = digits.substring(0, digits.length - 1);
      }
      final formatted = _formatDigits(digits, padSingle: false);
      return TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }

    // Support typing '/' to auto-pad single-digit day or month (e.g. "2/" -> "02/")
    if (newText.endsWith('/') && !oldText.endsWith('/')) {
      final parts = newText.split('/');
      if (parts.length == 2 && parts[0].length == 1 && RegExp(r'^\d$').hasMatch(parts[0])) {
        final d = parts[0] == '0' ? '01' : '0${parts[0]}';
        final out = '$d/';
        return TextEditingValue(text: out, selection: TextSelection.collapsed(offset: out.length));
      }
      if (parts.length == 3 && parts[1].length == 1 && RegExp(r'^\d$').hasMatch(parts[1])) {
        final m = parts[1] == '0' ? '01' : '0${parts[1]}';
        final out = '${parts[0]}/$m/';
        return TextEditingValue(text: out, selection: TextSelection.collapsed(offset: out.length));
      }
    }

    final digits = newText.replaceAll(RegExp(r'\D'), '');
    final formatted = _formatDigits(digits, padSingle: true);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  static String _formatDigits(String raw, {required bool padSingle}) {
    final buf = StringBuffer();
    var idx = 0;

    // Day (2 digits)
    if (idx < raw.length) {
      final d1 = int.parse(raw[idx]);
      if (padSingle && d1 >= 4) {
        buf.write('0$d1/');
        idx++;
      } else if (idx + 1 < raw.length) {
        var d2 = int.parse(raw[idx + 1]);
        var day = d1 * 10 + d2;
        if (day == 0) day = 1;
        if (day > 31) day = 31;
        buf.write('${day.toString().padLeft(2, '0')}/');
        idx += 2;
      } else {
        buf.write('$d1');
        return buf.toString();
      }
    }

    // Month (2 digits)
    if (idx < raw.length) {
      final m1 = int.parse(raw[idx]);
      if (padSingle && m1 >= 2) {
        buf.write('0$m1/');
        idx++;
      } else if (idx + 1 < raw.length) {
        var m2 = int.parse(raw[idx + 1]);
        var month = m1 * 10 + m2;
        if (month == 0) month = 1;
        if (month > 12) month = 12;
        buf.write('${month.toString().padLeft(2, '0')}/');
        idx += 2;
      } else {
        buf.write('$m1');
        return buf.toString();
      }
    }

    // Year (up to 4 digits)
    if (idx < raw.length) {
      final end = (idx + 4).clamp(idx, raw.length);
      buf.write(raw.substring(idx, end));
    }
    return buf.toString();
  }
}

/// First-run AI-guided scientific onboarding, and also "Edit profile" when [initial] is given.
class OnboardingScreen extends StatefulWidget {
  final UserProfile? initial;
  const OnboardingScreen({super.key, this.initial});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  // Shared / Edit-mode controllers
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _monthly = TextEditingController(text: '2');
  final _loseMonthly = TextEditingController();
  final _gainMonthly = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _steps = TextEditingController(text: '${AppConfig.defaultStepTarget}');
  final _why = TextEditingController();
  final _weak = TextEditingController();
  String _sex = 'male';
  String _activity = 'light';
  String _goal = 'lose';
  bool _veg = false;
  bool _saving = false;
  bool _tried = false;
  DateTime _targetDate = DateTime.now().add(const Duration(days: 30));
  DateTime _goalSetDate = DateTime.now();
  DateTime? _dob;
  String _editScheduleSummary = '';
  double? _editMaintKcal;

  // New-user 4-step AI onboarding state
  int _step = 0; // 0: Body & Schedule, 1: Health Chat, 2: Goal & 1-Month Target, 3: Scientific Plan
  bool _aiBusy = false;
  String? _aiError;

  // Step 0: Schedule chat
  final _scheduleInput = TextEditingController();
  final List<ChatTurn> _scheduleChat = [];
  int _scheduleRounds = 0;
  ScheduleAnalysis? _scheduleResult;

  // Step 1: Health issues chat
  final _healthInput = TextEditingController();
  final List<ChatTurn> _healthChat = [];
  int _healthRounds = 0;
  HealthAnalysis? _healthResult;

  // Step 2 -> 3: Goal + Scientific Plan
  String _wizardGoal = 'lose'; // lose | gain | bodybuilding | maintain
  ScientificPlan? _scientificPlan;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    if (p != null) {
      _name.text = p.name;
      _age.text = '${p.age}';
      _height.text = fmtNum(p.heightCm, 1);
      _weight.text = fmtNum(p.weightKg, 1);
      final m = fmtNum(p.monthlyChangeKg.abs() < 0.2 ? 2 : p.monthlyChangeKg, 1);
      final deltaKg = (p.targetWeightKg - p.weightKg).abs();
      final initialKg = deltaKg >= 0.2 ? fmtNum(deltaKg, 1) : m;
      _monthly.text = m;
      _loseMonthly.text = p.goal == 'lose' ? initialKg : '';
      _gainMonthly.text = p.goal == 'gain' ? initialKg : '';
      _why.text = p.why;
      _weak.text = p.weakMoments;
      _sex = p.sex;
      _activity = p.activity;
      _goal = p.goal;
      _veg = p.vegetarian;
      _editScheduleSummary = p.scheduleSummary;
      _editMaintKcal = p.estimatedMaintenanceKcal;
      final parsedSet = p.goalSetDateIso == null ? null : DateTime.tryParse(p.goalSetDateIso!);
      _goalSetDate = parsedSet ?? DateTime.now();
      final parsedDate = p.targetDateIso == null ? null : DateTime.tryParse(p.targetDateIso!);
      if (parsedDate != null && parsedDate.isAfter(DateTime.now())) {
        _targetDate = parsedDate;
      } else {
        _targetDate = DateTime.now().add(const Duration(days: 30));
      }
      final parsedDob = p.dobIso == null ? null : DateTime.tryParse(p.dobIso!);
      if (parsedDob != null) {
        _dob = parsedDob;
        _dobCtrl.text = _fmtDob(parsedDob);
        _age.text = '${_calcAge(parsedDob)}';
      }
      _steps.text = '${context.read<AppState>().settings.stepTarget}';
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _age,
      _height,
      _weight,
      _monthly,
      _loseMonthly,
      _gainMonthly,
      _dobCtrl,
      _steps,
      _why,
      _weak,
      _scheduleInput,
      _healthInput,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _num(TextEditingController c, String label, {String? suffix}) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: label, suffixText: suffix),
      );

  static String _fmtDob(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  static DateTime? _parseDob(String text) {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(text.trim());
    if (m == null) return null;
    final day = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    final year = int.parse(m.group(3)!);
    final now = DateTime.now();
    if (year < now.year - 90 || year > now.year - 18) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final d = DateTime(year, month, day);
    if (d.year != year || d.month != month || d.day != day) return null;
    if (d.isAfter(DateTime(now.year - 18, now.month, now.day))) return null;
    return d;
  }

  static int _calcAge(DateTime dob) {
    final now = DateTime.now();
    var age = now.year - dob.year;
    if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age.clamp(18, 90);
  }

  TextEditingController get _activeEditMonthly =>
      _goal == 'gain' ? _gainMonthly : _loseMonthly;

  static String _activityLabel(String code) {
    switch (code) {
      case 'sedentary':
        return 'Sedentary · Desk job, little exercise';
      case 'moderate':
        return 'Moderate · Active 3–5 days/week';
      case 'active':
        return 'Very active · Daily training or heavy work';
      default:
        return 'Light · Active 1–3 days/week';
    }
  }

  int get _targetDays {
    final d = dayStart(_targetDate).difference(dayStart(DateTime.now())).inDays;
    return d.clamp(7, 365).toInt();
  }

  // ------------------------------------------------------------------ Edit-profile helpers
  (UserProfile?, String?) _buildEditProfile() {
    final age = int.tryParse(_age.text.trim());
    final h = double.tryParse(_height.text.trim());
    final w = double.tryParse(_weight.text.trim());
    final kgChange = _goal == 'maintain' ? 0.0 : double.tryParse(_activeEditMonthly.text.trim());
    if (_name.text.trim().isEmpty) return (null, 'Enter your name.');
    if (age == null || age < 18 || age > 90) {
      return (null, 'Aarogya is for adults: enter an age from 18 to 90.');
    }
    if (h == null || h < 120 || h > 230) return (null, 'Enter your height in cm (120 to 230).');
    if (w == null || w < 30 || w > 250) return (null, 'Enter your weight in kg (30 to 250).');
    if (_goal != 'maintain' && (kgChange == null || kgChange < 0.2 || kgChange > 25)) {
      return (
        null,
        'Enter how many kg to ${_goal == 'lose' ? 'lose' : 'gain'} (0.2 to 25), or pick Maintain.'
      );
    }
    final days = _targetDays;
    final target = _goal == 'lose' ? w - kgChange! : (_goal == 'gain' ? w + kgChange! : w);
    final init = widget.initial!;
    return (
      init.copyWith(
        name: _name.text.trim(),
        age: age,
        sex: _sex,
        heightCm: h,
        weightKg: w,
        targetWeightKg: target,
        activity: _activity,
        goal: _goal,
        weeklyRateKg: _goal == 'maintain' ? 0.0 : kgChange! * 7 / days,
        vegetarian: _veg,
        why: _why.text.trim(),
        weakMoments: _weak.text.trim(),
        scheduleSummary: _editScheduleSummary,
        estimatedMaintenanceKcal: _editMaintKcal,
        targetDateIso: _targetDate.toIso8601String(),
        goalSetDateIso: _goalSetDate.toIso8601String(),
        dobIso: _dob?.toIso8601String(),
      ),
      null
    );
  }

  String _goalSummaryTitle() {
    switch (_goal) {
      case 'gain':
        return 'Gain Weight';
      case 'maintain':
        return 'Maintain Weight';
      default:
        return 'Lose Weight';
    }
  }

  Future<void> _openGoalEditorSheet(BuildContext context, double maxMonthly) async {
    var tempGoal = _goal;
    var tempDate = _targetDate;
    final loseCtrl = TextEditingController(text: _loseMonthly.text);
    final gainCtrl = TextEditingController(text: _gainMonthly.text);
    String? sheetErr;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final tt = Theme.of(ctx).textTheme;
          final activeCtrl = tempGoal == 'gain' ? gainCtrl : loseCtrl;
          final days = dayStart(tempDate).difference(dayStart(DateTime.now())).inDays.clamp(7, 365).toInt();
          final kgVal = tempGoal == 'maintain' ? 0.0 : double.tryParse(activeCtrl.text.trim());
          final validKg = tempGoal == 'maintain' || (kgVal != null && kgVal >= 0.2 && kgVal <= 25);

          Targets? preview;
          if (validKg) {
            final w = double.tryParse(_weight.text.trim()) ?? widget.initial!.weightKg;
            final h = double.tryParse(_height.text.trim()) ?? widget.initial!.heightCm;
            final age = int.tryParse(_age.text.trim()) ?? widget.initial!.age;
            final previewProfile = widget.initial!.copyWith(
              age: age,
              sex: _sex,
              heightCm: h,
              weightKg: w,
              targetWeightKg:
                  tempGoal == 'lose' ? w - kgVal! : (tempGoal == 'gain' ? w + kgVal! : w),
              activity: _activity,
              goal: tempGoal,
              weeklyRateKg: tempGoal == 'maintain' ? 0.0 : kgVal! * 7 / days,
            );
            preview = NutritionCalc.targets(previewProfile);
          }

          final bottom = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Change Your Goal',
                      style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Text(
                    'Changing your goal will automatically recalculate your daily calorie, protein, and macro plan.',
                    style: tt.bodySmall?.copyWith(color: Theme.of(ctx).hintColor),
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: 'lose',
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text('Lose', maxLines: 1)),
                      ),
                      ButtonSegment(
                        value: 'maintain',
                        label:
                            FittedBox(fit: BoxFit.scaleDown, child: Text('Maintain', maxLines: 1)),
                      ),
                      ButtonSegment(
                        value: 'gain',
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text('Gain', maxLines: 1)),
                      ),
                    ],
                    selected: {tempGoal},
                    onSelectionChanged: (v) => setS(() {
                      tempGoal = v.first;
                      sheetErr = null;
                    }),
                  ),
                  if (tempGoal != 'maintain') ...[
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('How many kg',
                                  style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: activeCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                onChanged: (_) => setS(() => sheetErr = null),
                                decoration: InputDecoration(
                                  hintText: tempGoal == 'lose' ? 'e.g. 2' : 'e.g. 1',
                                  suffixText: 'kg',
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Target date',
                                  style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 6),
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () async {
                                  final now = DateTime.now();
                                  final picked = await showDatePicker(
                                    context: ctx,
                                    initialDate: tempDate.isAfter(now.add(const Duration(days: 6)))
                                        ? tempDate
                                        : now.add(const Duration(days: 30)),
                                    firstDate: now.add(const Duration(days: 7)),
                                    lastDate: now.add(const Duration(days: 365)),
                                  );
                                  if (picked != null) setS(() => tempDate = picked);
                                },
                                child: InputDecorator(
                                  decoration: const InputDecoration(
                                    suffixIcon: Icon(Icons.calendar_today_rounded, size: 17),
                                  ),
                                  child: Text(
                                    fmtDate(tempDate),
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (tempGoal == 'lose' && ((kgVal ?? 0) * 30 / days) > maxMonthly)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Faster than safe pace. Plan will cap around ${fmtNum(maxMonthly, 1)} kg/month.',
                          style: tt.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.error),
                        ),
                      ),
                  ],
                  if (preview != null) ...[
                    const SizedBox(height: 14),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Updated plan preview',
                              style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(
                              '${preview.calories.round()} kcal/day  ·  protein ${preview.protein.round()} g'),
                          Text(
                              'Maintenance ${preview.tdee.round()} kcal  ·  gap ${preview.dailyDeficit.round()} kcal',
                              style: tt.bodySmall?.copyWith(color: Theme.of(ctx).hintColor)),
                        ],
                      ),
                    ),
                  ],
                  if (sheetErr != null) ...[
                    const SizedBox(height: 8),
                    Text(sheetErr!,
                        style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12.5)),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      onPressed: () {
                        if (!validKg) {
                          setS(() => sheetErr =
                              'Enter how many kg to ${tempGoal == 'lose' ? 'lose' : 'gain'} (0.2 to 25), or pick Maintain.');
                          return;
                        }
                        if (mounted) {
                          setState(() {
                            final changed = _goal != tempGoal ||
                                _loseMonthly.text != loseCtrl.text ||
                                _gainMonthly.text != gainCtrl.text ||
                                !sameDay(_targetDate, tempDate);
                            _goal = tempGoal;
                            _loseMonthly.text = loseCtrl.text;
                            _gainMonthly.text = gainCtrl.text;
                            _targetDate = tempDate;
                            if (changed) _goalSetDate = DateTime.now();
                            _tried = false;
                          });
                        }
                        Navigator.pop(ctx);
                      },
                      child: const Text(
                        'Update Goal',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    loseCtrl.dispose();
    gainCtrl.dispose();
  }

  Future<void> _openScheduleAiSheet(BuildContext context) async {
    final s = context.read<AppState>();
    final age = int.tryParse(_age.text.trim()) ?? widget.initial!.age;
    final h = double.tryParse(_height.text.trim()) ?? widget.initial!.heightCm;
    final w = double.tryParse(_weight.text.trim()) ?? widget.initial!.weightKg;
    final ctrl = TextEditingController();
    final dialogue = <ChatTurn>[];
    var rounds = 0;
    var busy = false;
    String? err;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Future<void> send() async {
            final msg = ctrl.text.trim();
            if (msg.isEmpty || busy) return;
            setS(() {
              busy = true;
              err = null;
              dialogue.add(ChatTurn('user', msg));
              ctrl.clear();
            });
            final res = await s.analyzeOnboardingSchedule(
              dialogue: List.of(dialogue),
              weightKg: w,
              heightCm: h,
              age: age,
              sex: _sex,
              forceComplete: rounds >= 2,
            );
            if (!ctx.mounted) return;
            if (res == null) {
              setS(() {
                busy = false;
                err = 'Could not reach AI right now. Check your connection or AI settings.';
              });
              return;
            }
            rounds++;
            if (res.complete) {
              if (mounted) {
                setState(() {
                  _activity = res.activityLevel;
                  _editScheduleSummary = res.summary;
                  _editMaintKcal = res.estimatedMaintenanceKcal;
                });
              }
              if (ctx.mounted) Navigator.pop(ctx);
            } else {
              setS(() {
                busy = false;
                dialogue.add(ChatTurn('assistant', res.questions.map((q) => '• $q').join('\n')));
              });
            }
          }

          final bottom = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Update your daily schedule',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'Tell AarogyaCharya your current daily routine (work/college hours, walking, workouts). AI will recalculate how active you are.',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).hintColor),
                ),
                const SizedBox(height: 12),
                for (final t in dialogue)
                  Align(
                    alignment: t.role == 'user' ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: t.role == 'user'
                            ? Theme.of(ctx).colorScheme.primaryContainer
                            : Theme.of(ctx).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(t.text, style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                TextField(
                  controller: ctrl,
                  minLines: 2,
                  maxLines: 4,
                  enabled: !busy,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Desk job 9–6, walk 25 min in evening, gym 3x/week',
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12.5)),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: busy ? null : send,
                  icon: busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.auto_awesome, size: 18),
                  label: Text(busy ? 'Analyzing...' : 'Analyze Schedule'),
                ),
              ],
            ),
          );
        },
      ),
    );
    ctrl.dispose();
  }

  Future<void> _saveEdit() async {
    final (p, err) = _buildEditProfile();
    if (p == null) {
      setState(() => _tried = true);
      if (err != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      }
      return;
    }
    setState(() => _saving = true);
    final s = context.read<AppState>();
    final steps = (int.tryParse(_steps.text.trim()) ?? AppConfig.defaultStepTarget).clamp(2000, 30000).toInt();
    await s.updateSettings(s.settings.copyWith(stepTarget: steps));
    await s.saveProfile(p, first: false);
    if (!mounted) return;
    Navigator.pop(context);
  }

  // ------------------------------------------------------------------ AI Onboarding handlers
  String? _validateBodyInputs() {
    final age = int.tryParse(_age.text.trim());
    final h = double.tryParse(_height.text.trim());
    final w = double.tryParse(_weight.text.trim());
    if (_name.text.trim().isEmpty) return 'Enter your name.';
    if (age == null || age < 18 || age > 90) return 'Enter an age between 18 and 90.';
    if (h == null || h < 120 || h > 230) return 'Enter your height in cm (120 to 230).';
    if (w == null || w < 30 || w > 250) return 'Enter your weight in kg (30 to 250).';
    return null;
  }

  Future<void> _submitSchedule() async {
    final bodyErr = _validateBodyInputs();
    if (bodyErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(bodyErr)));
      return;
    }
    final msg = _scheduleInput.text.trim();
    if (msg.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tell us about your daily schedule.')));
      return;
    }
    setState(() {
      _aiBusy = true;
      _aiError = null;
      _scheduleChat.add(ChatTurn('user', msg));
      _scheduleInput.clear();
    });

    final s = context.read<AppState>();
    final res = await s.analyzeOnboardingSchedule(
      dialogue: List.of(_scheduleChat),
      weightKg: double.parse(_weight.text.trim()),
      heightCm: double.parse(_height.text.trim()),
      age: int.parse(_age.text.trim()),
      sex: _sex,
      forceComplete: _scheduleRounds >= 2,
    );
    if (!mounted) return;
    if (res == null) {
      setState(() {
        _aiBusy = false;
        _aiError = 'AI service could not be reached (no offline fallback for initial plan). Please check your connection or AI settings and come back later.';
      });
      return;
    }

    setState(() {
      _aiBusy = false;
      _scheduleRounds++;
      if (res.complete) {
        _scheduleResult = res;
        _scheduleChat.add(ChatTurn('assistant', '${res.summary}\n\nEstimated daily calorie need: ~${res.estimatedMaintenanceKcal.round()} kcal/day.'));
      } else {
        _scheduleChat.add(ChatTurn('assistant', res.questions.map((q) => '• $q').join('\n')));
      }
    });
  }

  Future<void> _submitHealth() async {
    final msg = _healthInput.text.trim();
    if (msg.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please share any health issues, or type "none".')),
      );
      return;
    }
    setState(() {
      _aiBusy = true;
      _aiError = null;
      _healthChat.add(ChatTurn('user', msg));
      _healthInput.clear();
    });

    final s = context.read<AppState>();
    final res = await s.analyzeOnboardingHealth(
      dialogue: List.of(_healthChat),
      forceComplete: _healthRounds >= 1,
    );
    if (!mounted) return;
    if (res == null) {
      setState(() {
        _aiBusy = false;
        _aiError = 'AI service could not be reached (no offline fallback for initial plan). Please check your connection or AI settings and come back later.';
      });
      return;
    }

    setState(() {
      _aiBusy = false;
      _healthRounds++;
      if (res.complete) {
        _healthResult = res;
        _healthChat.add(ChatTurn('assistant', res.summary.isEmpty ? 'Noted. No specific dietary restrictions added.' : res.summary));
      } else {
        _healthChat.add(ChatTurn('assistant', res.questions.map((q) => '• $q').join('\n')));
      }
    });
  }

  Future<void> _generateScientificPlan() async {
    final monthly = _wizardGoal == 'maintain' ? 0.0 : double.tryParse(_monthly.text.trim());
    if (monthly == null || monthly < 0 || monthly > 8 || (_wizardGoal != 'maintain' && monthly < 0.1)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter your expected weight change in 1 month (0.2 to 8 kg).')),
      );
      return;
    }
    setState(() {
      _aiBusy = true;
      _aiError = null;
    });

    final s = context.read<AppState>();
    final plan = await s.generateScientificOnboardingPlan(
      age: int.parse(_age.text.trim()),
      sex: _sex,
      weightKg: double.parse(_weight.text.trim()),
      heightCm: double.parse(_height.text.trim()),
      goal: _wizardGoal,
      expectedChange1MonthKg: monthly,
      schedule: _scheduleResult!,
      health: _healthResult!,
    );
    if (!mounted) return;
    if (plan == null) {
      setState(() {
        _aiBusy = false;
        _aiError = 'AI service could not generate your scientific plan right now. Please check your connection or AI settings and come back later.';
      });
      return;
    }
    setState(() {
      _aiBusy = false;
      _scientificPlan = plan;
      _step = 3;
    });
  }

  Future<void> _finishOnboarding() async {
    final sp = _scientificPlan!;
    final sched = _scheduleResult!;
    final hlth = _healthResult!;
    final w = double.parse(_weight.text.trim());
    final h = double.parse(_height.text.trim());
    final age = int.parse(_age.text.trim());
    final monthly = _wizardGoal == 'maintain' ? 0.0 : (double.tryParse(_monthly.text.trim()) ?? 1.0);
    final mappedGoal = _wizardGoal == 'bodybuilding' ? 'gain' : _wizardGoal;
    final targetW = mappedGoal == 'lose' ? w - monthly : (mappedGoal == 'gain' ? w + monthly : w);

    final profile = UserProfile(
      name: _name.text.trim(),
      age: age,
      sex: _sex,
      heightCm: h,
      weightKg: w,
      targetWeightKg: targetW,
      activity: sched.activityLevel,
      goal: mappedGoal,
      weeklyRateKg: monthly * 7 / 30,
      vegetarian: _veg,
      why: _why.text.trim(),
      weakMoments: _weak.text.trim(),
      scheduleSummary: sched.summary,
      estimatedMaintenanceKcal: sched.estimatedMaintenanceKcal,
      healthIssuesSummary: hlth.summary,
      healthConditions: hlth.conditions,
      sugarMaxG: sp.sugarMaxG,
      planRationale: sp.rationale,
    );

    setState(() => _saving = true);
    await context.read<AppState>().saveScientificOnboarding(
          profileData: profile,
          scientificPlan: sp,
        );
  }

  Widget _aiErrorCard(VoidCallback onRetry) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        color: cs.errorContainer.withValues(alpha: 0.45),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.cloud_off, color: cs.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AI Unavailable',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold, color: cs.error),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Text(_aiError!, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            Row(children: [
              FilledButton.icon(
                onPressed: _aiBusy ? null : onRetry,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Retry'),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                icon: const Icon(Icons.key, size: 18),
                label: const Text('AI Settings'),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _chatBubble(ChatTurn turn) {
    final isUser = turn.role == 'user';
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: isUser ? cs.primaryContainer : cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(turn.text, style: Theme.of(context).textTheme.bodyMedium),
      ),
    );
  }

  // ------------------------------------------------------------------ Build
  @override
  Widget build(BuildContext context) {
    return AarogyaBackdrop(
      child: _editing ? _buildEditScaffold(context) : _buildWizardScaffold(context),
    );
  }

  Widget _buildWizardScaffold(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    const stepTitles = ['1. Daily Schedule', '2. Health Check', '3. Your Goal', '4. Scientific Plan'];

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Welcome to Aarogya'),
        leading: _step > 0 && _step < 3
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: _aiBusy ? null : () => setState(() => _step--),
              )
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
        children: [
          // Step indicator
          Row(
            children: [
              for (var i = 0; i < stepTitles.length; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: 5,
                    decoration: BoxDecoration(
                      color: i <= _step
                          ? Mq.accent(context)
                          : Theme.of(context).colorScheme.onSurface.withAlpha(20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(stepTitles[_step], style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),

          if (_step == 0) ...[
            Text(
              'Enter your body stats and tell us your daily schedule so our AI can estimate your exact daily calorie need.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _name,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(builder: (context, c) {
              final sexSeg = SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 'male',
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('Male', maxLines: 1)),
                  ),
                  ButtonSegment(
                    value: 'female',
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('Female', maxLines: 1)),
                  ),
                ],
                selected: {_sex},
                onSelectionChanged: (v) => setState(() => _sex = v.first),
              );
              if (c.maxWidth < 300) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _num(_age, 'Age'),
                  const SizedBox(height: 10),
                  sexSeg,
                ]);
              }
              return Row(children: [
                Expanded(flex: 2, child: _num(_age, 'Age')),
                const SizedBox(width: 10),
                Expanded(flex: 5, child: sexSeg),
              ]);
            }),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _num(_weight, 'Current Weight', suffix: 'kg')),
              const SizedBox(width: 10),
              Expanded(child: _num(_height, 'Height', suffix: 'cm')),
            ]),
            const SizedBox(height: 14),
            const SectionTitle('Tell us your daily schedule'),
            if (_scheduleChat.isNotEmpty) ...[
              for (final t in _scheduleChat) _chatBubble(t),
              const SizedBox(height: 8),
            ],
            if (_scheduleResult == null) ...[
              TextField(
                controller: _scheduleInput,
                minLines: 4,
                maxLines: 6,
                enabled: !_aiBusy,
                decoration: InputDecoration(
                  labelText: _scheduleChat.isEmpty ? 'Your daily schedule' : 'Your reply',
                  hintText: _scheduleChat.isEmpty
                      ? 'e.g. Wake up at 7 AM, 9-6 desk job,\n20 min evening walk, gym 3x/week,\nsleep around 11 PM.'
                      : 'Answer the AI questions above...',
                  hintMaxLines: 4,
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _aiBusy ? null : _submitSchedule,
                icon: _aiBusy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.auto_awesome),
                label: Text(_scheduleChat.isEmpty ? 'Analyze Schedule' : 'Send Reply'),
              ),
            ] else ...[
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    'Daily Calorie Need: ~${_scheduleResult!.estimatedMaintenanceKcal.round()} kcal/day',
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text('Activity level: ${_scheduleResult!.activityLevel}', style: tt.bodySmall),
                  if (_scheduleResult!.rationale.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(_scheduleResult!.rationale, style: tt.bodySmall),
                  ],
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => setState(() {
                  _aiError = null;
                  _step = 1;
                }),
                child: const Text('Next: Health Check'),
              ),
            ],
            if (_aiError != null) _aiErrorCard(_submitSchedule),
          ],

          if (_step == 1) ...[
            Text(
              'Any health issue or problem? (e.g., Diabetes, BP, hairfall, pimples, PCOS, thyroid, or type "none")',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 10),
            if (_healthChat.isNotEmpty) ...[
              for (final t in _healthChat) _chatBubble(t),
              const SizedBox(height: 8),
            ],
            if (_healthResult == null) ...[
              TextField(
                controller: _healthInput,
                minLines: 3,
                maxLines: 5,
                enabled: !_aiBusy,
                decoration: InputDecoration(
                  labelText: _healthChat.isEmpty ? 'Health issues or problems' : 'Your reply',
                  hintText: _healthChat.isEmpty
                      ? 'e.g. Diabetes (Type 2), high BP,\nhairfall, pimples, PCOS, thyroid,\nor type "none".'
                      : 'Answer the AI question above...',
                  hintMaxLines: 4,
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _aiBusy ? null : _submitHealth,
                icon: _aiBusy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.health_and_safety),
                label: Text(_healthChat.isEmpty ? 'Analyze Health Profile' : 'Send Reply'),
              ),
            ] else ...[
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Health Profile Stored', style: tt.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(_healthResult!.summary, style: tt.bodySmall),
                  if (_healthResult!.conditions.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [for (final c in _healthResult!.conditions) Chip(label: Text(c))],
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => setState(() {
                  _aiError = null;
                  _step = 2;
                }),
                child: const Text('Next: Goal & 1-Month Target'),
              ),
            ],
            if (_aiError != null) _aiErrorCard(_submitHealth),
          ],

          if (_step == 2) ...[
            const SectionTitle('What is your goal?'),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final g in const {
                'lose': 'Weight Loss',
                'gain': 'Weight Gain',
                'bodybuilding': 'Bodybuilding / Fitness',
                'maintain': 'Maintain Weight',
              }.entries)
                ChoiceChip(
                  label: Text(g.value),
                  selected: _wizardGoal == g.key,
                  onSelected: (_) => setState(() => _wizardGoal = g.key),
                ),
            ]),
            if (_wizardGoal != 'maintain') ...[
              const SizedBox(height: 14),
              _num(
                _monthly,
                'Expected weight ${_wizardGoal == 'lose' ? 'loss' : 'gain'} in 1 month',
                suffix: 'kg',
              ),
            ],
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('I am vegetarian'),
              subtitle: const Text('Hides egg and meat suggestions'),
              value: _veg,
              onChanged: (v) => setState(() => _veg = v),
            ),
            TextField(
              controller: _why,
              minLines: 2,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
              inputFormatters: const [_MaxNonSpaceLengthFormatter(_kMaxGoalChars)],
              decoration: InputDecoration(
                labelText: 'Your goal (shown at top of Home)',
                hintText: 'e.g. Drop belly fat and build lean strength',
                counterText: '${_nonSpaceCount(_why.text)}/$_kMaxGoalChars letters (excl. spaces)',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _aiBusy ? null : _generateScientificPlan,
              icon: _aiBusy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.science),
              label: const Text('Create Scientific Plan'),
            ),
            if (_aiError != null) _aiErrorCard(_generateScientificPlan),
          ],

          if (_step == 3 && _scientificPlan != null) ...[
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Your Daily Scientific Plan', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                _planRow('Daily Calorie Intake', '${_scientificPlan!.calories.round()} kcal / day'),
                _planRow('Protein Needed', '${_scientificPlan!.proteinG.round()} g / day'),
                _planRow('Carbs Needed', '${_scientificPlan!.carbsG.round()} g / day'),
                _planRow('Sugar Cap (Max)', '${_scientificPlan!.sugarMaxG.round()} g / day'),
                _planRow('Healthy Fats', '${_scientificPlan!.fatG.round()} g / day'),
                _planRow('Daily Step Goal', '${_scientificPlan!.stepTarget} steps / day'),
                if (_scientificPlan!.rationale.isNotEmpty) ...[
                  const Divider(height: 18),
                  Text(_scientificPlan!.rationale, style: tt.bodySmall),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _finishOnboarding,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(_saving ? 'Saving...' : 'Save to Phone DB & Start'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _planRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );

  Future<void> _openWhyEditorSheet(BuildContext context) async {
    final ctrl = TextEditingController(text: _why.text);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final bottom = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('In your own words',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'Shown at the top of Home every time you open the app.',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).hintColor),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  minLines: 2,
                  maxLines: 3,
                  autofocus: true,
                  onChanged: (_) => setS(() {}),
                  inputFormatters: const [_MaxNonSpaceLengthFormatter(_kMaxGoalChars)],
                  decoration: InputDecoration(
                    labelText: 'Your personal goal statement',
                    counterText:
                        '${_nonSpaceCount(ctrl.text)}/$_kMaxGoalChars letters (excl. spaces)',
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: () {
                      setState(() => _why.text = ctrl.text.trim());
                      Navigator.pop(ctx);
                    },
                    child: const Text('Update Statement',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    ctrl.dispose();
  }

  Widget _dateChip(IconData icon, String text) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Mq.glassSurface(context, darkAlpha: 10, lightAlpha: 210),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Mq.glassSubtleBorder(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            text,
            style: tt.labelSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _buildEditScaffold(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final (p, err) = _buildEditProfile();
    Targets? t;
    String? warn;
    if (p != null) {
      t = NutritionCalc.targets(p);
      warn = NutritionCalc.goalWarning(p);
    }
    final maxMonthly = AppConfig.maxWeeklyLossKg * 30 / 7;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Edit profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          const SectionTitle('About you'),
          TextField(
              controller: _name,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Name')),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, c) {
            final sexSeg = SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: 'male',
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text('Male', maxLines: 1)),
                ),
                ButtonSegment(
                  value: 'female',
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text('Female', maxLines: 1)),
                ),
              ],
              selected: {_sex},
              onSelectionChanged: (v) => setState(() => _sex = v.first),
            );
            if (c.maxWidth < 300) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _num(_age, 'Age'),
                const SizedBox(height: 10),
                sexSeg,
              ]);
            }
            return Row(children: [
              Expanded(flex: 2, child: _num(_age, 'Age')),
              const SizedBox(width: 10),
              Expanded(flex: 5, child: sexSeg),
            ]);
          }),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _num(_height, 'Height', suffix: 'cm')),
            const SizedBox(width: 10),
            Expanded(child: _num(_weight, 'Weight', suffix: 'kg')),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _dobCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: const [_DobInputFormatter()],
                onChanged: (v) {
                  final parsed = _parseDob(v);
                  setState(() {
                    if (parsed != null) {
                      _dob = parsed;
                      _age.text = '${_calcAge(parsed)}';
                    } else if (v.trim().isEmpty) {
                      _dob = null;
                    }
                  });
                },
                decoration: InputDecoration(
                  labelText: 'Date of Birth',
                  hintText: 'DD/MM/YYYY',
                  suffixIcon: IconButton(
                    tooltip: 'Pick date',
                    icon: const Icon(Icons.cake_outlined, size: 18),
                    onPressed: () async {
                      final now = DateTime.now();
                      final initial = _dob ??
                          DateTime(
                            now.year - (int.tryParse(_age.text.trim()) ?? 25),
                            now.month,
                            now.day,
                          );
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: initial,
                        firstDate: DateTime(now.year - 90),
                        lastDate: DateTime(now.year - 18, now.month, now.day),
                      );
                      if (picked != null) {
                        setState(() {
                          _dob = picked;
                          _dobCtrl.text = _fmtDob(picked);
                          _age.text = '${_calcAge(picked)}';
                        });
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: _num(_steps, 'Daily step goal')),
          ]),
          const SectionTitle('How active are you?'),
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withAlpha(Mq.isDark(context) ? 18 : 10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.directions_run_rounded,
                          size: 18, color: Theme.of(context).colorScheme.onSurface),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _activityLabel(_activity),
                            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'AI-assessed from schedule',
                            style: tt.labelSmall?.copyWith(
                              color: Theme.of(context).hintColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Update schedule with AI',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.edit_outlined,
                          size: 17, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      onPressed: () => _openScheduleAiSheet(context),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _editScheduleSummary.isNotEmpty
                      ? _editScheduleSummary
                      : 'Tap the pencil to tell AarogyaCharya your current daily routine.',
                  style: tt.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('Your goal'),
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: (_goal == 'lose'
                                ? Mq.good
                                : (_goal == 'gain' ? Mq.cyan : Theme.of(context).colorScheme.onSurface))
                            .withAlpha(Mq.isDark(context) ? 28 : 20),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _goal == 'lose'
                            ? Icons.trending_down_rounded
                            : (_goal == 'gain'
                                ? Icons.trending_up_rounded
                                : Icons.balance_rounded),
                        size: 18,
                        color: _goal == 'lose'
                            ? Mq.good
                            : (_goal == 'gain'
                                ? Mq.cyan
                                : Theme.of(context).colorScheme.onSurface),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        _goal == 'maintain'
                            ? _goalSummaryTitle()
                            : '${_goalSummaryTitle()} · ${_activeEditMonthly.text.trim()} kg',
                        style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Change goal',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.edit_outlined,
                          size: 17, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      onPressed: () => _openGoalEditorSheet(context, maxMonthly),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _dateChip(Icons.flag_outlined, 'Set ${fmtDate(_goalSetDate)}'),
                    if (_goal != 'maintain')
                      _dateChip(Icons.event_outlined, 'Target ${fmtDate(_targetDate)}'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (t != null)
            Panel(
              onTap: () => showFormulaExplainSheet(context),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('My plan',
                          style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    Text('Explain',
                        style: tt.labelMedium?.copyWith(
                          color: Theme.of(context).hintColor,
                          fontWeight: FontWeight.w700,
                        )),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: Theme.of(context).hintColor),
                  ],
                ),
                const SizedBox(height: 6),
                Text('${t.calories.round()} kcal per day  |  protein ${t.protein.round()} g'),
                Text('Maintenance: ${t.tdee.round()} kcal  |  daily gap: ${t.dailyDeficit.round()} kcal',
                    style: tt.bodySmall),
                if (t.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(t.note,
                        style: tt.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
                  ),
                if (warn != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(warn, style: tt.bodySmall),
                  ),
              ]),
            )
          else if (_tried && err != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(err, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SectionTitle('Food'),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('I am vegetarian'),
              subtitle: const Text('Hides egg and meat suggestions'),
              value: _veg,
              onChanged: (v) => setState(() => _veg = v),
            ),
          ),
          const SectionTitle('In your own words'),
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _why.text.trim().isNotEmpty
                            ? _why.text.trim()
                            : 'Tap the pencil to write your personal goal.',
                        style: tt.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontStyle: FontStyle.italic,
                          color: _why.text.trim().isNotEmpty
                              ? Theme.of(context).colorScheme.onSurface
                              : Theme.of(context).hintColor,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Shown at the top of Home',
                        style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit statement',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.edit_outlined,
                      size: 17, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  onPressed: () => _openWhyEditorSheet(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _saving ? null : _saveEdit,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  : const Text(
                      'Save Changes',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
