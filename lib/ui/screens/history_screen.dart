import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/energy_widgets.dart';

/// The log of finished days: what each day did to your weight, newest first.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final goal = s.profile?.goal ?? 'lose';
    final list = s.recentReports(30);
    final week = list.where((v) => v.day.isAfter(addDays(dayStart(s.now), -8))).toList();
    final sum = week.fold<double>(0, (a, v) => a + v.fatKg);
    return AarogyaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Daily weight log')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    week.isEmpty
                        ? 'No finished days yet'
                        : 'Last ${week.length} logged day${week.length == 1 ? '' : 's'}: about ${signedKg(sum)} kg of fat',
                    style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                    'Each day is an estimate from calories eaten against calories burned (resting body, daily movement, steps and exercise). Small daily numbers are normal: 0.1 kg of fat is about 770 kcal.',
                    style: tt.bodySmall?.copyWith(height: 1.38)),
              ]),
            ),
            const SizedBox(height: 10),
            const EstimateNote(),
            const SizedBox(height: 10),
            if (list.isEmpty)
              Panel(
                child: Text(
                    'Your first report appears after midnight, once you have logged a day.',
                    style: tt.bodyMedium),
              ),
            for (final v in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  onTap: () => showDayDetail(context, v),
                  padding: const EdgeInsets.all(14),
                  radius: 20,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Container(
                      width: 5,
                      height: 50,
                      decoration: BoxDecoration(
                        color: toneFor(goal, v.fatKg),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${fmtWeekday(v.day)} ${fmtDate(v.day)}',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('You ${v.headline}', style: tt.bodyMedium),
                        const SizedBox(height: 2),
                        Text(
                            'Ate ${v.kcal.round()} · burned ${v.burnTotal.round()} kcal · ${v.steps} steps'
                            '${v.exerciseKcal > 0 ? ' · exercise ${v.exerciseKcal.round()} kcal' : ''}',
                            style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Pill(signedKg(v.fatKg), toneFor(goal, v.fatKg)),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
