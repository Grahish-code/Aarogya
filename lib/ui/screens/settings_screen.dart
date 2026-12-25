import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/text_utils.dart';
import '../../models/app_settings.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'custom_dishes_screen.dart';
import 'onboarding_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _gemini = TextEditingController();
  final _groq = TextEditingController();
  final _router = TextEditingController();
  final _cUrl = TextEditingController();
  final _cKey = TextEditingController();
  final _cModel = TextEditingController();
  final _notes = TextEditingController();
  final _memoryAdd = TextEditingController();
  bool _loaded = false;
  bool _rawMemoryEdit = false;

  void _load(AppState s) {
    if (_loaded) return;
    _loaded = true;
    final a = s.aiSettings;
    _gemini.text = a.gemini;
    _groq.text = a.groq;
    _router.text = a.openRouter;
    _cUrl.text = a.customBaseUrl;
    _cKey.text = a.customApiKey;
    _cModel.text = a.customModel;
    _notes.text = s.notes;
  }

  @override
  void dispose() {
    for (final c in [_gemini, _groq, _router, _cUrl, _cKey, _cModel, _notes, _memoryAdd]) {
      c.dispose();
    }
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  List<String> _memoryItems(String raw) {
    return raw
        .split(RegExp(r'[\n;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _addMemoryItem(AppState s, String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    final items = _memoryItems(s.notes);
    if (!items.any((x) => x.toLowerCase() == text.toLowerCase())) {
      items.add(text);
    }
    final joined = items.join('\n');
    _notes.text = joined;
    _memoryAdd.clear();
    await s.saveNotes(joined);
    if (mounted) _toast('Added to coach memory');
  }

  Future<void> _removeMemoryItem(AppState s, int index) async {
    final items = _memoryItems(s.notes);
    if (index < 0 || index >= items.length) return;
    items.removeAt(index);
    final joined = items.join('\n');
    _notes.text = joined;
    await s.saveNotes(joined);
  }

  Future<void> _pickTime(AppState s, int current, AppSettings Function(AppSettings, int) apply) async {
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60));
    if (t != null) await s.updateSettings(apply(s.settings, t.hour * 60 + t.minute));
  }

  Future<void> _stepGoal(AppState s) async {
    final c = TextEditingController(text: '${s.settings.stepTarget}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Daily step goal'),
        content: TextField(controller: c, keyboardType: TextInputType.number),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(c.text.trim())),
              child: const Text('Save')),
        ],
      ),
    );
    if (v != null && v >= 2000 && v <= 30000) {
      await s.updateSettings(s.settings.copyWith(stepTarget: v));
    }
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _openApiSheet(BuildContext context, AppState s) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 4, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Advanced Model Settings',
                        style: Theme.of(ctx)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  Pill(
                    s.coach.hasAi ? 'Connected' : 'Offline',
                    s.coach.hasAi ? Mq.good : Mq.neutral,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Optional custom API keys stored locally on this phone. Providers fall back in order: Gemini → Groq → OpenRouter → Custom endpoint.',
                style: Theme.of(ctx)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(ctx).hintColor),
              ),
              _KeyField(_gemini, 'Gemini API key'),
              _KeyField(_groq, 'Groq API key'),
              _KeyField(_router, 'OpenRouter API key'),
              const SizedBox(height: 10),
              Text('Local / Self-hosted (Ollama / LM Studio)',
                  style: Theme.of(ctx).textTheme.labelLarge),
              _KeyField(_cUrl, 'Base URL, e.g. http://192.168.1.10:11434/v1', secret: false),
              _KeyField(_cModel, 'Model name, e.g. qwen2.5:7b', secret: false),
              _KeyField(_cKey, 'API key (optional)'),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    await s.saveAiKeys(
                      gemini: _gemini.text,
                      groq: _groq.text,
                      openRouter: _router.text,
                      customUrl: _cUrl.text,
                      customKey: _cKey.text,
                      customModel: _cModel.text,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) _toast('Model settings saved');
                  },
                  child: const Text('Save settings'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    _load(s);
    final p = s.profile;
    final st = s.settings;
    final tt = Theme.of(context).textTheme;
    final t = s.targets;
    final memItems = _memoryItems(s.notes);

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 20 + MediaQuery.of(context).padding.bottom),
        children: [
          if (p != null && t != null)
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        p.name.trim().isEmpty ? 'A' : p.name.trim()[0].toUpperCase(),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onPrimary,
                          fontWeight: FontWeight.w900,
                          fontSize: 19,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                          Text(
                            '${t.calories.round()} kcal/day · P ${t.protein.round()} g',
                            style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                    '${p.goal == 'lose' ? 'Lose' : (p.goal == 'gain' ? 'Gain' : 'Maintain')}'
                    '${p.goal == 'maintain' ? '' : ' ${fmtNum(p.monthlyChangeKg, 1)} kg in 30 days'}'
                    ' · ${fmtNum(p.weightKg, 1)} kg now, target ${fmtNum(p.targetWeightKg, 1)} kg'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('Profile'),
                      onPressed: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => OnboardingScreen(initial: p))),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.restaurant_menu_rounded, size: 17),
                      label: const Text('Custom Dishes'),
                      onPressed: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => const CustomDishesScreen())),
                    ),
                  ],
                ),
              ]),
            ),
          const SectionTitle('About you & memory'),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Coach Memory',
                      style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: Icon(_rawMemoryEdit ? Icons.style_outlined : Icons.notes_rounded, size: 16),
                    label: Text(_rawMemoryEdit ? 'Tag view' : 'Edit text',
                        style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      _notes.text = s.notes;
                      setState(() => _rawMemoryEdit = !_rawMemoryEdit);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Habits, cravings, dietary preferences, or allergies ArogyaCharya should always remember.',
                style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 12),
              if (!_rawMemoryEdit) ...[
                if (memItems.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Mq.glassSurface(context, darkAlpha: 8, lightAlpha: 185),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Mq.glassSubtleBorder(context)),
                    ),
                    child: Text(
                      'No personal notes yet. Add one below or say "remember: ..." in chat.',
                      style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < memItems.length; i++)
                        InputChip(
                          label: Text(memItems[i]),
                          deleteIcon: const Icon(Icons.close_rounded, size: 15),
                          onDeleted: () async {
                            final item = memItems[i];
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                scrollable: true,
                                title: const Text('Remove memory?'),
                                content: Text(
                                    'Are you sure you want to remove "$item" from Coach Memory?'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('Remove'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) await _removeMemoryItem(s, i);
                          },
                        ),
                    ],
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _memoryAdd,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (val) => _addMemoryItem(s, val),
                        decoration: const InputDecoration(
                          hintText: 'Add a habit, allergy, or trigger...',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => _addMemoryItem(s, _memoryAdd.text),
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ] else ...[
                TextField(
                  controller: _notes,
                  minLines: 3,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    hintText: 'One note per line...',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () async {
                      await s.saveNotes(_notes.text.trim());
                      setState(() => _rawMemoryEdit = false);
                      if (mounted) _toast('Memory saved');
                    },
                    child: const Text('Save notes'),
                  ),
                ),
              ],
            ]),
          ),
          const SectionTitle('Steps'),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
            child: Column(children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.directions_walk_rounded),
                title: Text(s.stepsAllowed ? 'Step tracking is on' : 'Step tracking is off'),
                subtitle: const Text('Health Connect (Android) or Apple Health (iPhone)'),
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    var ok = true;
                    if (s.stepsAllowed) {
                      await s.syncSteps(days: 7);
                    } else {
                      ok = await s.connectHealth();
                    }
                    if (mounted) _toast(ok ? 'Steps synced' : 'Could not connect');
                  },
                  child: Text(s.stepsAllowed ? 'Sync' : 'Connect'),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Daily step goal'),
                trailing: Text('${st.stepTarget}', style: const TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => _stepGoal(s),
              ),
            ]),
          ),
          const SectionTitle('Reminders'),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
            child: Column(children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Daily reminders'),
                subtitle: const Text('Meal check-ins, your promises, craving hour'),
                value: st.remindersOn,
                onChanged: (v) => s.setRemindersOn(v),
              ),
              if (st.remindersOn) ...[
                _TimeTile('Breakfast check-in', st.breakfastMin,
                    () => _pickTime(s, st.breakfastMin, (a, m) => a.copyWith(breakfastMin: m))),
                _TimeTile('Lunch check-in', st.lunchMin,
                    () => _pickTime(s, st.lunchMin, (a, m) => a.copyWith(lunchMin: m))),
                _TimeTile('Evening check-in', st.eveningMin,
                    () => _pickTime(s, st.eveningMin, (a, m) => a.copyWith(eveningMin: m))),
                _TimeTile('Dinner check-in', st.dinnerMin,
                    () => _pickTime(s, st.dinnerMin, (a, m) => a.copyWith(dinnerMin: m))),
                _TimeTile('Promise reminder', st.promiseMin,
                    () => _pickTime(s, st.promiseMin, (a, m) => a.copyWith(promiseMin: m))),
              ],
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Late-night eating starts at'),
                subtitle: Slider(
                  min: 20,
                  max: 23,
                  divisions: 3,
                  label: '${st.lateHour}:00',
                  value: st.lateHour.clamp(20, 23).toDouble(),
                  onChanged: (v) => s.updateSettings(st.copyWith(lateHour: v.round())),
                ),
                trailing: Text('${st.lateHour}:00'),
              ),
            ]),
          ),
          const SectionTitle('Data & advanced'),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
            child: Column(children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.copy_all_outlined),
                title: const Text('Copy my data as JSON'),
                subtitle: const Text('Backup of everything on this phone'),
                onTap: () async {
                  final json = await s.exportJson();
                  await Clipboard.setData(ClipboardData(text: json));
                  if (mounted) _toast('Copied to clipboard');
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Clear conversation'),
                onTap: () async {
                  if (await _confirm('Clear the conversation?',
                      'Food log, promises and progress are not affected.', 'Clear')) {
                    await s.clearChat();
                  }
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.tune_rounded),
                title: const Text('Advanced model settings'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openApiSheet(context, s),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.error),
                title: Text('Erase everything',
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
                subtitle: const Text('Profile, food log, promises, progress'),
                onTap: () async {
                  if (await _confirm('Erase all data?',
                      'This cannot be undone. Copy your data first if you want a backup.', 'Erase')) {
                    await s.wipeAll();
                  }
                },
              ),
            ]),
          ),
          const SizedBox(height: 18),
          Text(
            'Aarogya gives general diet guidance, not medical advice. Calorie and burn figures are estimates. If you feel dizzy or unwell, or have a medical condition, speak to a doctor.',
            style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
          ),
        ],
      ),
    );
  }
}

class _TimeTile extends StatelessWidget {
  final String label;
  final int minutes;
  final VoidCallback onTap;
  const _TimeTile(this.label, this.minutes, this.onTap);

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        trailing: Text(fmtMinutes(minutes), style: const TextStyle(fontWeight: FontWeight.w700)),
        onTap: onTap,
      );
}

class _KeyField extends StatelessWidget {
  final TextEditingController c;
  final String label;
  final bool secret;
  const _KeyField(this.c, this.label, {this.secret = true});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextField(
          controller: c,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: label),
        ),
      );
}
