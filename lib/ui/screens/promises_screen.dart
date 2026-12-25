import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../models/promise.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class PromisesScreen extends StatelessWidget {
  const PromisesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final active = s.activePromises;
    final past = s.promises.where((p) => !p.isInEffect(s.now)).toList();
    final cs = Theme.of(context).colorScheme;
    final totalResisted =
        s.promises.fold<int>(0, (sum, p) => sum + p.resistCount);
    final totalClean = active.isEmpty
        ? 0
        : active.map((p) => p.cleanDays(s.now)).reduce((a, b) => a > b ? a : b);
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const Text('Promises')),
      floatingActionButton: (active.isEmpty && past.isEmpty)
          ? null
          : FloatingActionButton.extended(
              backgroundColor: cs.primary,
              foregroundColor: cs.onPrimary,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              onPressed: () => _addDialog(context, s),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New promise', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 68 + MediaQuery.of(context).padding.bottom),
        children: [
          if (active.isNotEmpty || past.isNotEmpty) ...[
            Row(
              children: [
                _PromiseMetricTile('Active', '${active.length}'),
                const SizedBox(width: 8),
                _PromiseMetricTile('Resisted', '$totalResisted'),
                const SizedBox(width: 8),
                _PromiseMetricTile('Best streak', '${totalClean}d'),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (active.isEmpty)
            _EmptyPromisesView(
              hasPast: past.isNotEmpty,
              onCreateCustom: () => _addDialog(context, s),
              onPickPreset: (food, aliases, days, tags) => _addDialog(
                context,
                s,
                initialFood: food,
                initialAliases: aliases,
                initialDays: days,
                initialTags: tags,
              ),
            ),
          for (final p in active) ...[_PromiseCard(p), const SizedBox(height: 10)],
          if (past.isNotEmpty) const SectionTitle('Past promises'),
          for (final p in past)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                child: Row(children: [
                  Icon(p.status == 'completed' ? Icons.emoji_events : Icons.cancel_outlined,
                      color: p.status == 'completed' ? Mq.good : Mq.neutral),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('No ${p.food} for ${p.durationDays} days',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                          '${p.status == 'completed' ? 'Completed' : 'Abandoned'} | ${p.breakCount} breaks | ${p.resistCount} cravings resisted',
                          style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => s.deletePromise(p),
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _addDialog(
    BuildContext context,
    AppState s, {
    String initialFood = '',
    String initialAliases = '',
    int initialDays = 30,
    List<String> initialTags = const [],
  }) async {
    final food = TextEditingController(text: initialFood);
    final aliases = TextEditingController(text: initialAliases);
    final days = TextEditingController(text: '$initialDays');
    final reason = TextEditingController();
    var rule = 'keepDeadline';
    final tags = <String>{...initialTags};
    String? error;
    const tagOptions = {
      'sweet': 'Any sweet',
      'sugary_drink': 'Sugary drinks',
      'fried': 'Fried food',
      'junk': 'Junk food',
      'alcohol': 'Alcohol',
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
        scrollable: true,
          title: const Text('New promise'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: food,
                  decoration: const InputDecoration(
                      labelText: 'I will not eat or drink...', hintText: 'hot chocolate')),
              const SizedBox(height: 8),
              TextField(
                  controller: aliases,
                  decoration: const InputDecoration(
                      labelText: 'Other names (comma separated)',
                      hintText: 'hot choco, cocoa')),
              const SizedBox(height: 8),
              TextField(
                  controller: days,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'For how many days?')),
              const SizedBox(height: 8),
              TextField(
                  controller: reason,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Why? (shown back to you when tempted)')),
              const SizedBox(height: 12),
              Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Also block everything in these groups',
                      style: Theme.of(ctx).textTheme.labelLarge)),
              Wrap(spacing: 6, children: [
                for (final e in tagOptions.entries)
                  FilterChip(
                    label: Text(e.value),
                    selected: tags.contains(e.key),
                    onSelected: (v) => setS(() => v ? tags.add(e.key) : tags.remove(e.key)),
                  ),
              ]),
              const SizedBox(height: 12),
              Align(
                  alignment: Alignment.centerLeft,
                  child: Text('If I break it', style: Theme.of(ctx).textTheme.labelLarge)),
              const SizedBox(height: 4),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 'keepDeadline',
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('Keep deadline', maxLines: 1)),
                  ),
                  ButtonSegment(
                    value: 'resetTimer',
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('Restart timer', maxLines: 1)),
                  ),
                ],
                selected: {rule},
                onSelectionChanged: (v) => setS(() => rule = v.first),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  rule == 'keepDeadline'
                      ? 'The end date stays. The break count stays on screen.'
                      : 'The days start again from the day you slip.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final d = int.tryParse(days.text.trim());
                if (food.text.trim().isEmpty || d == null || d < 1 || d > 365) {
                  setS(() => error = 'Enter what to avoid and a number of days (1 to 365).');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Promise'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await s.addPromise(
        food: food.text.trim(),
        aliases: aliases.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        tags: tags.toList(),
        days: int.parse(days.text.trim()),
        reason: reason.text.trim(),
        breakRule: rule,
      );
    }
  }
}

class _PromiseCard extends StatelessWidget {
  final Promise p;
  const _PromiseCard(this.p);

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final now = s.now;
    final tt = Theme.of(context).textTheme;
    final broken = p.breakCount > 0;
    final color = broken ? Mq.bad : Mq.good;
    final frac = p.durationDays <= 0 ? 0.0 : p.dayNumber(now) / p.durationDays;
    return Panel(
      borderColor: broken ? Mq.bad.withAlpha(90) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 4,
            height: 22,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text('No ${p.food}',
                style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          ),
          Pill(broken ? 'Broken ${p.breakCount}x' : 'Clean', color),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'abandon') await s.abandonPromise(p);
              if (v == 'delete') await s.deletePromise(p);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'abandon', child: Text('Give up on this promise')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ]),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                  'Day ${p.dayNumber(now)} of ${p.durationDays} · ${p.daysLeft(now)}d left · ends ${fmtDate(p.lastDay)}',
                  style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
            ),
            Text('${(frac.clamp(0.0, 1.0) * 100).round()}%',
                style: tt.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: frac.clamp(0.0, 1.0).toDouble(),
            minHeight: 6,
            color: color,
            backgroundColor: Mq.isDark(context)
                ? Colors.white.withAlpha(18)
                : Colors.black.withAlpha(14),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 6, children: [
          Pill('Breaks: ${p.breakCount}', broken ? Mq.bad : Mq.neutral),
          Pill('Resisted: ${p.resistCount}', Mq.good),
          Pill('Clean days: ${p.cleanDays(now)}', Mq.accent(context)),
          if (p.lastBreak != null) Pill('Last: ${fmtDate(p.lastBreak!)}', Mq.ok),
        ]),
        if (p.reason.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('"${p.reason.trim()}"',
                style: tt.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
          ),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (context, c) {
          final resistBtn = OutlinedButton.icon(
            icon: const Icon(Icons.shield_outlined, size: 18),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('I resisted', maxLines: 1),
            ),
            onPressed: () async {
              await s.manualResist(p);
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Craving resisted. Well done.')));
              }
            },
          );
          final slipBtn = OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Mq.bad),
            icon: const Icon(Icons.warning_amber_rounded, size: 18),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('I slipped', maxLines: 1),
            ),
            onPressed: () => _slip(context, s),
          );
          if (c.maxWidth < 260) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [resistBtn, const SizedBox(height: 8), slipBtn],
            );
          }
          return Row(children: [
            Expanded(child: resistBtn),
            const SizedBox(width: 10),
            Expanded(child: slipBtn),
          ]);
        }),
      ]),
    );
  }

  Future<void> _slip(BuildContext context, AppState s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Log a slip?'),
        content: Text(
            'This records break #${p.breakCount + 1} on "no ${p.food}". It will stay on every screen until the promise ends. Honesty is the point.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes, I slipped')),
        ],
      ),
    );
    if (ok != true) return;
    final res = await s.manualBreak(p);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('ArogyaCharya'),
        content: SingleChildScrollView(child: Text(res.reply)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('I will do better'))],
      ),
    );
  }
}

class _PromiseMetricTile extends StatelessWidget {
  final String label;
  final String value;
  const _PromiseMetricTile(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Expanded(
      child: Panel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  maxLines: 1,
                  style: tt.titleLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
            ),
            const SizedBox(height: 2),
            Text(label, style: tt.labelSmall?.copyWith(color: Theme.of(context).hintColor)),
          ],
        ),
      ),
    );
  }
}

class _EmptyPromisesView extends StatelessWidget {
  final bool hasPast;
  final VoidCallback onCreateCustom;
  final void Function(String food, String aliases, int days, List<String> tags) onPickPreset;

  const _EmptyPromisesView({
    required this.hasPast,
    required this.onCreateCustom,
    required this.onPickPreset,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final accent = Mq.accent(context);

    const presets = [
      (
        'Added Sugar & Sweets',
        '30 days · Blocks sweets & sugary drinks',
        Icons.cookie_outlined,
        'sweets or sugary foods',
        'mithai, chocolate, cake, dessert',
        30,
        ['sweet', 'sugary_drink'],
      ),
      (
        'Cold Drinks & Soda',
        '21 days · Blocks sugary beverages',
        Icons.local_drink_outlined,
        'sugary drinks',
        'soda, coke, pepsi, cold drink, packaged juice',
        21,
        ['sugary_drink'],
      ),
      (
        'Fried & Junk Snacks',
        '14 days · Blocks chips, samosa & fast food',
        Icons.fastfood_outlined,
        'fried or junk food',
        'chips, kurkure, samosa, pakora, burger, pizza',
        14,
        ['fried', 'junk'],
      ),
      (
        'Late-Night Desserts',
        '14 days · Stay strong after dinner',
        Icons.icecream_outlined,
        'ice cream & desserts',
        'ice cream, gulab jamun, brownie, pastry',
        14,
        ['sweet'],
      ),
    ];

    Widget stepRow(IconData icon, String title, String sub) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: cs.onSurface.withAlpha(Mq.isDark(context) ? 16 : 10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 16, color: cs.onSurface),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                  Text(sub,
                      style: tt.bodySmall?.copyWith(
                        color: Theme.of(context).hintColor,
                        height: 1.35,
                      )),
                ],
              ),
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!hasPast) ...[
          Panel(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: accent.withAlpha(22),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent.withAlpha(70)),
                  ),
                  child: Icon(Icons.verified_user_outlined, color: accent, size: 24),
                ),
                const SizedBox(height: 14),
                Text(
                  'Make one honest promise',
                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Commit to avoiding one specific trigger food for a set number of days. ArogyaCharya keeps you accountable automatically.',
                  style: tt.bodyMedium?.copyWith(
                    color: Theme.of(context).hintColor,
                    height: 1.42,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onCreateCustom,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Create custom promise'),
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('Quick starters'),
        ] else ...[
          Panel(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(Icons.verified_user_outlined, size: 20, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No active promise right now. Pick a quick starter below or tap + New promise.',
                    style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('Start another'),
        ],
        for (final item in presets)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              onTap: () => onPickPreset(item.$4, item.$5, item.$6, item.$7),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              radius: 16,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: Mq.glassSurface(context, darkAlpha: 14, lightAlpha: 185),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Mq.glassSubtleBorder(context)),
                    ),
                    child: Icon(item.$3, size: 18, color: cs.onSurface),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.$1,
                            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(item.$2,
                            style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
                      ],
                    ),
                  ),
                  Icon(Icons.arrow_forward_ios_rounded,
                      size: 13, color: Theme.of(context).hintColor),
                ],
              ),
            ),
          ),
        if (!hasPast) ...[
          const SectionTitle('How promises work'),
          Panel(
            child: Column(
              children: [
                stepRow(
                  Icons.restaurant_outlined,
                  'Automatically tracked in your food log',
                  'Any matching food you log flags a slip without manual checking.',
                ),
                const SizedBox(height: 12),
                stepRow(
                  Icons.shield_outlined,
                  'Cravings become wins',
                  'Say "craving ..." in chat or tap I resisted to build clean resilience.',
                ),
                const SizedBox(height: 12),
                stepRow(
                  Icons.visibility_outlined,
                  'Accountability stays visible',
                  'Broken promises stay pinned on Today until the promise period finishes.',
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
