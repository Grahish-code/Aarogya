import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../models/day_verdict.dart';
import '../../models/log_entry.dart';
import '../../state/app_state.dart';
import '../screens/history_screen.dart';
import '../theme.dart';
import 'common.dart';

/// Green when the day moved weight toward the goal, amber when it is neutral,
/// red when it moved away.
Color toneFor(String goal, double fatKg) {
  if (goal == 'lose') return fatKg <= -0.005 ? Mq.good : (fatKg < 0.03 ? Mq.ok : Mq.bad);
  if (goal == 'gain') return fatKg >= 0.005 ? Mq.good : (fatKg > -0.03 ? Mq.ok : Mq.bad);
  return fatKg.abs() <= 0.03 ? Mq.good : (fatKg.abs() <= 0.08 ? Mq.ok : Mq.bad);
}

String signedKg(double v) => '${v >= 0 ? '+' : '-'}${v.abs().toStringAsFixed(2)}';

// -------------------------------------------------------------- yesterday
class YesterdayCard extends StatelessWidget {
  const YesterdayCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final v = s.yesterdayReport;
    final goal = s.profile?.goal ?? 'lose';

    if (v == null || !v.hasReport) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(children: [
          const Icon(Icons.insights_outlined, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Yesterday', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                  v == null
                      ? 'No report yet. Log your food today and tomorrow you will see how today moved your weight.'
                      : 'Nothing was logged yesterday, so there is no estimate. Log everything today.',
                  style: tt.bodyMedium),
            ]),
          ),
        ]),
      );
    }
    final color = toneFor(goal, v.fatKg);
    final up = v.fatKg >= 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withAlpha(26),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: color.withAlpha(80)),
          ),
          child: Icon(
            up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            color: color,
            size: 21,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Yesterday you ${v.headline}',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
                'Fat change ${v.rangeText} · Ate ${v.kcal.round()} kcal, burned ~${v.burnTotal.round()}',
                style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
            if (s.paceLineFor(v).isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(s.paceLineFor(v), style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------- today card
class TodayBalanceCard extends StatelessWidget {
  const TodayBalanceCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final r = s.todayReport;
    final comp = s.compensationText();
    Widget stat(String a, String b) => Padding(
          padding: const EdgeInsets.only(right: 18, bottom: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a, style: tt.labelSmall),
            Text(b, style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ]),
        );
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Today\'s balance', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(children: [
          stat('Eaten', '${r.intake.round()} kcal'),
          stat('Burned (whole day)', '${r.burn.round()} kcal'),
          stat('Extra walking', '${r.stepsKcal.round()} kcal'),
          stat('Exercise', '${r.exerciseKcal.round()} kcal'),
        ]),
        const SizedBox(height: 2),
        Text(
          r.hasData
              ? 'If the day ended now you would be ${r.headline(past: false)} (estimate).'
              : 'Log your first meal to see how today is going.',
          style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Burn counts your whole day (resting body, daily movement, extra steps and exercise), so the number is lower early in the day and rises as you eat.',
          style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
        ),
        if (comp.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Mq.bad.withAlpha(24), borderRadius: BorderRadius.circular(12)),
            child: Text(comp, style: tt.bodyMedium),
          ),
        ],
      ]),
    );
  }
}

// -------------------------------------------------------------- disclaimer
/// A gentle note under the daily weight log: an estimate, not a measurement.
class EstimateNote extends StatelessWidget {
  const EstimateNote({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withAlpha(10) : Colors.white.withAlpha(155),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Mq.glassSubtleBorder(context)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, size: 17, color: Theme.of(context).hintColor),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            'These figures come from a science-based calorie balance of everything you log. '
            'Aarogya is still improving, so please read them as an informed estimate, '
            'not a measurement or a promise. Every body responds differently, and your real change on the scale may vary.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Theme.of(context).hintColor, height: 1.38),
          ),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------ change strip
class ChangeStrip extends StatelessWidget {
  const ChangeStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final dark = Mq.isDark(context);
    final goal = s.profile?.goal ?? 'lose';
    final today = dayStart(s.now);
    final byDay = {for (final v in s.verdicts) dayKey(v.day): v};
    final tr = s.todayReport;
    final cells = <Widget>[];
    for (var i = 6; i >= 0; i--) {
      final d = addDays(today, -i);
      final v = byDay[dayKey(d)];
      double? val;
      var live = false;
      if (i == 0) {
        if (tr.hasData) {
          val = tr.fatKg;
          live = true;
        }
      } else if (v != null && v.hasReport) {
        val = v.fatKg;
      }
      final color = val == null ? Mq.neutral : toneFor(goal, val);
      cells.add(Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: (v != null && v.hasReport) ? () => showDayDetail(context, v) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    i == 0 ? 'Today' : fmtWeekday(d),
                    style: tt.labelSmall?.copyWith(
                      fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                    ),
                  )),
              const SizedBox(height: 5),
              Container(
                height: 36,
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: val == null
                      ? (dark ? Colors.white.withAlpha(12) : Colors.black.withAlpha(12))
                      : (live ? color.withAlpha(38) : color.withAlpha(dark ? 215 : 230)),
                  borderRadius: BorderRadius.circular(12),
                  border: live
                      ? Border.all(color: color, width: 1.8)
                      : Border.all(color: Colors.white.withAlpha(val == null ? 18 : 50)),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(val == null ? '--' : signedKg(val),
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: (val == null || live)
                                ? (live ? color : Theme.of(context).hintColor)
                                : Colors.white)),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: cells),
        const SizedBox(height: 10),
        Text(
            'Estimated fat change per day in kg. Green moves you toward your goal. Tap a day for details.',
            style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
        const SizedBox(height: 10),
        const EstimateNote(),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
            icon: const Icon(Icons.calendar_month_rounded, size: 17),
            label: const Text('Open full log'),
          ),
        ),
      ]),
    );
  }
}

// -------------------------------------------------------------- day detail
void showDayDetail(BuildContext context, DayVerdict v) {
  final s = context.read<AppState>();
  final tt = Theme.of(context).textTheme;
  Widget row(String a, String b) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(a, style: tt.bodySmall)),
          Expanded(
              flex: 4,
              child: Text(b,
                  textAlign: TextAlign.right,
                  style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w800))),
        ]),
      );
  final walk = (v.burnTotal - v.exerciseKcal);
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text('${fmtWeekday(v.day)} ${fmtDate(v.day)}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!v.hasReport)
            const Text('Nothing was logged this day, so there is no estimate.')
          else ...[
            Text('You ${v.headline}.', style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Mq.glassSurface(ctx),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Mq.glassSubtleBorder(ctx)),
              ),
              child: Column(children: [
                row('Estimated fat change', v.rangeText),
                row('Best single guess', '${signedKg(v.fatKg)} kg'),
                const Divider(height: 16),
                row('Food eaten', '${v.kcal.round()} kcal'),
                row('Burned in total', '${v.burnTotal.round()} kcal'),
                row('  resting + walking + daily life', '${walk.round()} kcal'),
                row('  logged exercise', '${v.exerciseKcal.round()} kcal'),
                row('Net', '${v.netKcal.round()} kcal'),
                row('Steps', '${v.steps}'),
                row('Protein', '${v.protein.round()} g'),
              ]),
            ),
            const SizedBox(height: 10),
            if (s.paceLineFor(v).isNotEmpty) Text(s.paceLineFor(v), style: tt.bodySmall),
            if (v.estimatedItems > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${v.estimatedItems} food(s) were AI estimates, which widens the range.',
                  style: tt.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            Text(
                'The range is an 80% estimate from calories in and out (7700 kcal = 1 kg of fat). The scale can differ by up to a kg from water and food in your gut.',
                style: tt.bodySmall?.copyWith(color: Theme.of(ctx).hintColor)),
          ],
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

// ------------------------------------------------------------ meal detail
/// What is inside one logged meal, with a way to correct any food in it.
void showMealDetail(BuildContext context, LogEntry e) {
  final s = context.read<AppState>();
  final tt = Theme.of(context).textTheme;
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text('${e.meal[0].toUpperCase()}${e.meal.substring(1)}: ${e.kcal.round()} kcal'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < e.parts.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Mq.glassSurface(ctx),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Mq.glassSubtleBorder(ctx)),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                        '${e.parts[i].qty == 1 ? '' : '${e.parts[i].qty == e.parts[i].qty.roundToDouble() ? e.parts[i].qty.round() : e.parts[i].qty}x '}${e.parts[i].name}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                        '${e.parts[i].kcal.round()} kcal · P ${e.parts[i].protein.round()} g'
                        '${e.parts[i].estimated ? ' · estimated (±${(e.parts[i].unc * 100).round()}%)' : ''}',
                        style: tt.bodySmall),
                  ]),
                ),
                IconButton(
                  tooltip: 'Edit quantity & timing',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _editPart(context, s, e, i);
                  },
                ),
              ]),
            ),
          const SizedBox(height: 4),
          Text(
              'Total protein ${e.protein.round()} g. Tap the pencil to change quantity or meal timing.',
              style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

Future<void> _editPart(BuildContext context, AppState s, LogEntry e, int i) async {
  final p = e.parts[i];
  final qtyCtrl = TextEditingController(
      text: p.qty == p.qty.roundToDouble() ? p.qty.round().toString() : p.qty.toStringAsFixed(2));
  var selectedMeal = e.meal;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final tt = Theme.of(ctx).textTheme;
        return AlertDialog(
          scrollable: true,
          title: Text(
            p.name,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: tt.titleMedium,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: qtyCtrl,
                autofocus: false,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  suffixText: p.unit,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final q in const [0.5, 1.0, 1.5, 2.0, 3.0])
                    ActionChip(
                      label: Text('${q == q.roundToDouble() ? q.round() : q}x'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setDialogState(() {
                        qtyCtrl.text = q == q.roundToDouble() ? '${q.round()}' : '$q';
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'TIMING',
                style: tt.labelSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: Theme.of(ctx).hintColor,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final m in const [
                    ('breakfast', 'Breakfast'),
                    ('lunch', 'Lunch'),
                    ('snack', 'Snack'),
                    ('dinner', 'Evening / Dinner'),
                  ])
                    ChoiceChip(
                      label: Text(m.$2),
                      selected: selectedMeal == m.$1,
                      onSelected: (_) => setDialogState(() => selectedMeal = m.$1),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        );
      },
    ),
  );
  final newQty = double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
  qtyCtrl.dispose();
  if (ok != true || newQty == null || newQty <= 0 || newQty > 50) return;
  await s.updatePartQuantityAndMeal(e, i, newQty, selectedMeal);
  if (selectedMeal != e.meal || !context.mounted) return;
  LogEntry? fresh;
  for (final x in s.todayLogs) {
    if (x.id == e.id) fresh = x;
  }
  if (fresh != null && context.mounted) showMealDetail(context, fresh);
}
