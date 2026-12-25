import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/text_utils.dart';
import '../../models/misc.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class WeightDeepAnalyzeScreen extends StatelessWidget {
  const WeightDeepAnalyzeScreen({super.key});

  Future<void> _logWeight(BuildContext context, AppState s) async {
    final c = TextEditingController(
      text: s.weights.isEmpty ? '' : fmtNum(s.weights.last.kg, 1),
    );
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Log your weight'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Current weight',
            suffixText: 'kg',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.trim())),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 300), c.dispose);
    if (v != null && v > 25 && v < 300) {
      await s.logWeight(v);
    }
  }

  List<_EstPoint> _buildEstimatedSeries(AppState s) {
    final today = dayStart(s.now);
    final p = s.profile;
    final weights = List<WeightEntry>.from(s.weights)
      ..sort((a, b) => a.day.compareTo(b.day));
    final verdicts = List.of(s.verdicts)..sort((a, b) => a.day.compareTo(b.day));

    DateTime start = today;
    if (weights.isNotEmpty) {
      final d = dayStart(weights.first.day);
      if (d.isBefore(start)) start = d;
    }
    if (verdicts.isNotEmpty) {
      final d = dayStart(verdicts.first.day);
      if (d.isBefore(start)) start = d;
    }

    final wMap = {for (final w in weights) dayKey(w.day): w};
    final vMap = {for (final v in verdicts) dayKey(v.day): v};

    // Anchor starting weight from earliest weigh-in (or profile starting weight)
    double cur = weights.isNotEmpty ? weights.first.kg : (p?.weightKg ?? 70.0);

    final points = <_EstPoint>[];
    var d = start;
    while (!d.isAfter(today)) {
      final k = dayKey(d);
      bool hasLog = false;
      if (wMap.containsKey(k)) {
        // Re-anchor to the user's actual scale weigh-in on that day and estimate from there
        cur = wMap[k]!.kg;
        hasLog = true;
      } else if (sameDay(d, today)) {
        if (s.todayReport.hasData) {
          cur += s.todayReport.fatKg;
          hasLog = true;
        }
        // If no logs found today, weight stays identical to the day before
      } else {
        final v = vMap[k];
        if (v != null && v.hasReport) {
          cur += v.fatKg;
          hasLog = true;
        }
        // If no logs found on day d, weight stays identical to the day before
      }
      points.add(_EstPoint(day: d, kg: cur, logged: hasLog));
      d = addDays(d, 1);
    }
    return points;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final dark = Mq.isDark(context);
    final accent = Mq.accent(context);
    final target = s.profile?.targetWeightKg;

    final estPoints = _buildEstimatedSeries(s);
    final estToday = estPoints.isEmpty ? (s.profile?.weightKg ?? 0) : estPoints.last.kg;
    final estStart = estPoints.isEmpty ? estToday : estPoints.first.kg;
    final estDelta = estPoints.length > 1 ? (estToday - estStart) : 0.0;

    final loggedList = List<WeightEntry>.from(s.weights)
      ..sort((a, b) => a.day.compareTo(b.day));
    final latestLogged = loggedList.isEmpty ? null : loggedList.last;
    final loggedDelta = loggedList.length > 1
        ? (loggedList.last.kg - loggedList.first.kg)
        : null;

    return AarogyaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Deep Analyze')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            18,
            8,
            18,
            32 + MediaQuery.of(context).padding.bottom,
          ),
          children: [
            // Open hero comparison strip (symmetric left & right columns, no outer box)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ESTIMATED WEIGHT',
                          style: tt.labelSmall?.copyWith(
                            color: Theme.of(context).hintColor,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.9,
                            fontSize: 10.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Today',
                          style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                fmtNum(estToday, 1),
                                style: tt.displaySmall?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1.0,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'kg',
                                style: tt.titleSmall?.copyWith(
                                  color: Theme.of(context).hintColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (estPoints.length > 1)
                              Pill(
                                '${estDelta <= 0 ? '↓' : '↑'} ${fmtNum(estDelta.abs(), 1)} kg',
                                estDelta <= 0 ? Mq.good : Mq.ok,
                              )
                            else
                              Text(
                                'From food & steps',
                                style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  VerticalDivider(
                    width: 28,
                    thickness: 0.8,
                    color: Mq.glassBorder(context),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LOGGED WEIGHT',
                          style: tt.labelSmall?.copyWith(
                            color: Theme.of(context).hintColor,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.9,
                            fontSize: 10.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          latestLogged == null ? 'Not logged' : fmtDate(latestLogged.day),
                          style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                latestLogged == null ? '--' : fmtNum(latestLogged.kg, 1),
                                style: tt.displaySmall?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1.0,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                              if (latestLogged != null) ...[
                                const SizedBox(width: 4),
                                Text(
                                  'kg',
                                  style: tt.titleSmall?.copyWith(
                                    color: Theme.of(context).hintColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (loggedDelta != null)
                              Pill(
                                '${loggedDelta <= 0 ? '↓' : '↑'} ${fmtNum(loggedDelta.abs(), 1)} kg',
                                loggedDelta <= 0 ? Mq.good : Mq.ok,
                              )
                            else
                              Text(
                                latestLogged == null ? 'No weigh-in yet' : 'First weigh-in',
                                style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Divider(height: 1, thickness: 0.7, color: Mq.glassSubtleBorder(context)),
            const SizedBox(height: 16),

            // 15-day scale check-in countdown / reminder before weight trend
            _WeighInCountdownStrip(
              latestLogged: latestLogged,
              today: dayStart(s.now),
              estToday: estToday,
              onLog: () => _logWeight(context, s),
            ),

            const SizedBox(height: 18),
            Divider(height: 1, thickness: 0.7, color: Mq.glassSubtleBorder(context)),
            const SizedBox(height: 18),

            // Graph 1: Estimated daily weight curve (from food & movement logs)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Estimated weight trend',
                          style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        'Syncs to your scale weigh-ins, then updates daily from calories in vs. out. Swipe to see earlier months or tap any dot.',
                        style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _OpenWeightGraph(
              points: estPoints.map((e) => e.kg).toList(),
              dates: estPoints.map((e) => e.day).toList(),
              loggedFlags: estPoints.map((e) => e.logged).toList(),
              lineColor: accent,
              target: target,
              dark: dark,
              emptyLabel: 'Log meals for a day to start building your estimated weight curve.',
            ),

            const SizedBox(height: 24),
            Divider(height: 1, thickness: 0.7, color: Mq.glassSubtleBorder(context)),
            const SizedBox(height: 18),

            // Graph 2: User's own logged scale weights
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Your logged weights',
                          style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        'Actual scale weigh-ins entered by you.',
                        style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => _logWeight(context, s),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Log', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _OpenWeightGraph(
              points: loggedList.map((e) => e.kg).toList(),
              dates: loggedList.map((e) => e.day).toList(),
              loggedFlags: List.filled(loggedList.length, true),
              lineColor: Mq.cyan,
              target: target,
              dark: dark,
              emptyLabel: loggedList.length == 1
                  ? 'Logged ${fmtNum(loggedList.first.kg, 1)} kg on ${fmtDate(loggedList.first.day)}. Add another weigh-in later to plot the curve.'
                  : 'No scale weigh-ins logged yet.',
            ),
            if (loggedList.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final w in loggedList.reversed.take(5))
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Mq.glassSurface(context, darkAlpha: 10, lightAlpha: 210),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Mq.glassSubtleBorder(context)),
                      ),
                      child: Text(
                        '${fmtDate(w.day)} · ${fmtNum(w.kg, 1)} kg',
                        style: tt.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ],

            const SizedBox(height: 24),
            // Editorial unboxed tip bar
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 3,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(
                      color: cs.onSurface.withAlpha(180),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tip: Try to log your weight once every 15 days',
                          style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Daily scale numbers bounce around from water and food in your gut. Weighing once every 15 days lets you compare real body-fat change against your daily food & movement estimate.',
                          style: tt.bodySmall?.copyWith(
                            color: Theme.of(context).hintColor,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EstPoint {
  final DateTime day;
  final double kg;
  final bool logged;
  const _EstPoint({required this.day, required this.kg, required this.logged});
}

class _WeighInCountdownStrip extends StatelessWidget {
  final WeightEntry? latestLogged;
  final DateTime today;
  final double estToday;
  final VoidCallback onLog;

  const _WeighInCountdownStrip({
    required this.latestLogged,
    required this.today,
    required this.estToday,
    required this.onLog,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final hint = Theme.of(context).hintColor;
    final dark = Mq.isDark(context);

    final last = latestLogged;
    final rawDaysSince = last == null ? null : daysBetween(last.day, today);
    final daysSince = rawDaysSince == null ? null : (rawDaysSince < 0 ? 0 : rawDaysSince);
    final daysLeft = daysSince == null ? 0 : (15 - daysSince);
    final overdue = daysSince == null || daysSince >= 15;
    final monthPassed = daysSince != null && daysSince >= 30;

    final accentColor = !overdue
        ? Mq.good
        : (monthPassed || daysSince == null ? Mq.bad : Mq.ok);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 3,
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: !overdue && last != null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'NEXT WEIGH-IN CHECK',
                            style: tt.labelSmall?.copyWith(
                              color: hint,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              fontSize: 10.5,
                            ),
                          ),
                          const Spacer(),
                          Pill('$daysSince / 15 d', accentColor),
                        ],
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              '$daysLeft',
                              style: tt.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.8,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              daysLeft == 1 ? 'day left to log weight' : 'days left to log weight',
                              style: tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.onSurface.withAlpha(210),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: (daysSince / 15).clamp(0.0, 1.0),
                          minHeight: 4,
                          color: accentColor,
                          backgroundColor: dark
                              ? Colors.white.withAlpha(18)
                              : Colors.black.withAlpha(12),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        daysSince == 0
                            ? 'Logged today (${fmtNum(last.kg, 1)} kg) · Est. today ${fmtNum(estToday, 1)} kg'
                            : 'Last logged ${fmtDate(last.day)} (${fmtNum(last.kg, 1)} kg) · Est. today ${fmtNum(estToday, 1)} kg',
                        style: tt.bodySmall?.copyWith(color: hint),
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Pill(
                              last == null
                                  ? 'No weigh-in logged'
                                  : (monthPassed ? '30+ days passed' : '15+ days passed'),
                              accentColor,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              last == null
                                  ? 'You have not logged your weight yet. Kindly log the weight.'
                                  : (monthPassed
                                      ? 'You logged your weight last 30 days ago. Kindly log the weight.'
                                      : 'You logged your weight last on ${fmtDate(last.day)}. Kindly log the weight.'),
                              style: tt.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          minimumSize: const Size(0, 34),
                          side: BorderSide(color: accentColor.withAlpha(140)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: onLog,
                        icon: Icon(Icons.add_rounded, size: 16, color: accentColor),
                        label: Text(
                          'Log',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: accentColor,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _OpenWeightGraph extends StatefulWidget {
  final List<double> points;
  final List<DateTime> dates;
  final List<bool> loggedFlags;
  final Color lineColor;
  final double? target;
  final bool dark;
  final String emptyLabel;
  final int visibleDays;

  const _OpenWeightGraph({
    required this.points,
    required this.dates,
    required this.loggedFlags,
    required this.lineColor,
    required this.target,
    required this.dark,
    required this.emptyLabel,
    this.visibleDays = 30,
  });

  @override
  State<_OpenWeightGraph> createState() => _OpenWeightGraphState();
}

class _OpenWeightGraphState extends State<_OpenWeightGraph> {
  static const double _chartHeight = 140.0;
  static const double _padTop = 12.0;
  static const double _padBottom = 12.0;
  static const double _padH = 12.0;

  ScrollController? _hCtrl;
  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant _OpenWeightGraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points.length != widget.points.length) {
      _selectedIndex = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hCtrl != null && _hCtrl!.hasClients) {
          _hCtrl!.jumpTo(_hCtrl!.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _hCtrl?.dispose();
    super.dispose();
  }

  (double lo, double hi) _bounds() {
    var lo = widget.points.reduce(math.min);
    var hi = widget.points.reduce(math.max);
    if (widget.target != null) {
      if (widget.target! < lo) lo = widget.target!;
      if (widget.target! > hi) hi = widget.target!;
    }
    if (hi - lo < 0.5) {
      hi += 0.3;
      lo -= 0.3;
    }
    return (lo, hi);
  }

  List<Offset> _computeOffsets(double canvasWidth, double lo, double hi) {
    final n = widget.points.length;
    final w = canvasWidth - _padH * 2;
    final h = _chartHeight - _padTop - _padBottom;
    return [
      for (var i = 0; i < n; i++)
        Offset(
          _padH + w * i / (n - 1),
          _padTop + (1.0 - (widget.points[i] - lo) / (hi - lo)) * h,
        ),
    ];
  }

  void _handleTap(Offset localPos, List<Offset> pts) {
    int? bestIdx;
    var bestDist = 28.0;
    for (var i = 0; i < pts.length; i++) {
      final d = (pts[i] - localPos).distance;
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    if (bestIdx == null) {
      if (_selectedIndex != null) setState(() => _selectedIndex = null);
      return;
    }
    setState(() {
      _selectedIndex = (_selectedIndex == bestIdx) ? null : bestIdx;
    });
  }

  Widget _buildDateRow(
    BuildContext context,
    double canvasWidth,
    bool isScrollable,
    TextStyle? labelStyle,
  ) {
    final dates = widget.dates;
    if (!isScrollable) {
      return SizedBox(
        width: canvasWidth,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(fmtDate(dates.first), style: labelStyle),
            Text(fmtDate(dates.last), style: labelStyle),
          ],
        ),
      );
    }

    final n = dates.length;
    final w = canvasWidth - _padH * 2;
    final ticks = <Widget>[
      Positioned(
        left: 2,
        top: 0,
        child: Text(fmtDate(dates.first), style: labelStyle),
      ),
      Positioned(
        right: 2,
        top: 0,
        child: Text(fmtDate(dates.last), style: labelStyle),
      ),
    ];
    for (var i = 7; i < n - 4; i += 7) {
      final x = _padH + w * i / (n - 1);
      if (x > 52 && x < canvasWidth - 62) {
        ticks.add(
          Positioned(
            left: x - 20,
            top: 0,
            child: SizedBox(
              width: 44,
              child: Text(
                fmtDate(dates[i]),
                textAlign: TextAlign.center,
                style: labelStyle,
              ),
            ),
          ),
        );
      }
    }
    return SizedBox(
      width: canvasWidth,
      height: 16,
      child: Stack(clipBehavior: Clip.none, children: ticks),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    if (widget.points.length < 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          widget.emptyLabel,
          style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor, height: 1.4),
        ),
      );
    }

    final (lo, hi) = _bounds();
    final labelStyle = tt.labelSmall?.copyWith(
      color: Theme.of(context).hintColor,
      fontSize: 10.5,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: _chartHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fmtNum(hi, 1),
                  style: tt.labelSmall?.copyWith(
                    color: Theme.of(context).hintColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  fmtNum(lo, 1),
                  style: tt.labelSmall?.copyWith(
                    color: Theme.of(context).hintColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final viewportW = constraints.maxWidth;
              final n = widget.points.length;
              final isScrollable = n > widget.visibleDays;
              final canvasWidth = isScrollable
                  ? _padH * 2 +
                      ((viewportW - _padH * 2) / (widget.visibleDays - 1)) * (n - 1)
                  : viewportW;
              final maxScroll = math.max(0.0, canvasWidth - viewportW);
              _hCtrl ??= ScrollController(initialScrollOffset: maxScroll);

              final pts = _computeOffsets(canvasWidth, lo, hi);
              final sel = (_selectedIndex != null && _selectedIndex! < pts.length)
                  ? _selectedIndex!
                  : null;

              const boxW = 92.0;
              final selPt = sel == null ? null : pts[sel];
              final double boxLeft = selPt == null
                  ? 0.0
                  : (selPt.dx - boxW / 2)
                      .clamp(4.0, math.max(4.0, canvasWidth - boxW - 4.0))
                      .toDouble();
              final boxTop = selPt == null
                  ? 0.0
                  : (selPt.dy >= 52.0 ? selPt.dy - 48.0 : selPt.dy + 12.0);

              return SingleChildScrollView(
                controller: _hCtrl,
                scrollDirection: Axis.horizontal,
                physics: isScrollable
                    ? const BouncingScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => _handleTap(d.localPosition, pts),
                      child: SizedBox(
                        width: canvasWidth,
                        height: _chartHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _DeepGraphPainter(
                                  values: widget.points,
                                  loggedFlags: widget.loggedFlags,
                                  color: widget.lineColor,
                                  target: widget.target,
                                  dark: widget.dark,
                                  selectedIndex: sel,
                                ),
                              ),
                            ),
                            if (sel != null && selPt != null)
                              Positioned(
                                left: boxLeft,
                                top: boxTop,
                                width: boxW,
                                child: IgnorePointer(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withAlpha(110),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(11),
                                      child: BackdropFilter(
                                        filter: GlassBlur.subtle(12),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                Colors.white.withAlpha(32),
                                                const Color(0xFF16171C).withAlpha(225),
                                                const Color(0xFF09090B).withAlpha(238),
                                              ],
                                              stops: const [0.0, 0.5, 1.0],
                                            ),
                                            borderRadius: BorderRadius.circular(11),
                                            border: Border.all(
                                              color: Colors.white.withAlpha(55),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '${fmtNum(widget.points[sel], 1)} kg',
                                                maxLines: 1,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 12,
                                                  fontFeatures: [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                              Text(
                                                fmtDate(widget.dates[sel]),
                                                maxLines: 1,
                                                style: TextStyle(
                                                  color: Colors.white.withAlpha(190),
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    _buildDateRow(context, canvasWidth, isScrollable, labelStyle),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DeepGraphPainter extends CustomPainter {
  final List<double> values;
  final List<bool> loggedFlags;
  final Color color;
  final double? target;
  final bool dark;
  final int? selectedIndex;

  _DeepGraphPainter({
    required this.values,
    required this.loggedFlags,
    required this.color,
    required this.target,
    required this.dark,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var lo = values.reduce(math.min);
    var hi = values.reduce(math.max);
    if (target != null) {
      if (target! < lo) lo = target!;
      if (target! > hi) hi = target!;
    }
    if (hi - lo < 0.5) {
      hi += 0.3;
      lo -= 0.3;
    }

    const padTop = 12.0;
    const padBottom = 12.0;
    const padH = 12.0;
    final w = size.width - padH * 2;
    final h = size.height - padTop - padBottom;
    if (w <= 0 || h <= 0) return;

    double y(double val) => padTop + (1.0 - (val - lo) / (hi - lo)) * h;

    final gridPaint = Paint()
      ..color = (dark ? Colors.white : Colors.black).withAlpha(18)
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(padH, padTop), Offset(size.width - padH, padTop), gridPaint);
    canvas.drawLine(Offset(padH, padTop + h), Offset(size.width - padH, padTop + h), gridPaint);

    if (target != null) {
      final ty = y(target!);
      final tp = Paint()
        ..color = Mq.good.withAlpha(130)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      for (var dx = padH; dx < size.width - padH; dx += 9.0) {
        final end = (dx + 5.0).clamp(padH, size.width - padH);
        canvas.drawLine(Offset(dx, ty), Offset(end, ty), tp);
      }
    }

    final pts = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(padH + w * i / (values.length - 1), y(values[i])),
    ];

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final p0 = pts[i - 1];
      final p1 = pts[i];
      final dx = p1.dx - p0.dx;
      path.cubicTo(p0.dx + dx * 0.45, p0.dy, p0.dx + dx * 0.55, p1.dy, p1.dx, p1.dy);
    }

    final fill = Path.from(path)
      ..lineTo(pts.last.dx, padTop + h)
      ..lineTo(pts.first.dx, padTop + h)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withAlpha(46), color.withAlpha(0)],
        ).createShader(Rect.fromLTWH(0, padTop, size.width, h)),
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );

    if (selectedIndex != null && selectedIndex! < pts.length) {
      final sp = pts[selectedIndex!];
      canvas.drawLine(
        Offset(sp.dx, padTop),
        Offset(sp.dx, padTop + h),
        Paint()
          ..color = color.withAlpha(90)
          ..strokeWidth = 1.0,
      );
    }

    for (var i = 0; i < pts.length - 1; i++) {
      if (loggedFlags[i]) {
        canvas.drawCircle(pts[i], 2.8, Paint()..color = color.withAlpha(200));
      } else {
        canvas.drawCircle(pts[i], 1.8, Paint()..color = color.withAlpha(90));
      }
    }

    canvas.drawCircle(pts.last, 7.5, Paint()..color = color.withAlpha(65));
    canvas.drawCircle(pts.last, 4.0, Paint()..color = color);

    if (selectedIndex != null && selectedIndex! < pts.length) {
      final sp = pts[selectedIndex!];
      canvas.drawCircle(sp, 8.5, Paint()..color = color.withAlpha(75));
      canvas.drawCircle(sp, 4.6, Paint()..color = Colors.white);
      canvas.drawCircle(sp, 3.0, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _DeepGraphPainter old) =>
      old.values != values ||
      old.target != target ||
      old.dark != dark ||
      old.color != color ||
      old.selectedIndex != selectedIndex;
}
