import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/text_utils.dart';
import '../../models/misc.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/energy_widgets.dart';
import '../widgets/markdown_text.dart';
import 'chat_screen.dart';
import 'weight_deep_analyze_screen.dart';

class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const Text('Progress')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 20 + MediaQuery.of(context).padding.bottom),
        children: [
          const _HealthyDaysSection(),
          const SizedBox(height: 18),
          Divider(height: 1, thickness: 0.7, color: Mq.glassSubtleBorder(context)),
          const SectionTitle('Personal insight'),
          const _TipCard(),
          const SectionTitle('Yesterday'),
          const YesterdayCard(),
          const SectionTitle('Weight & trend'),
          _WeightCard(weights: s.weights, target: s.profile?.targetWeightKg),
        ],
      ),
    );
  }
}

class _HealthyDaysSection extends StatelessWidget {
  const _HealthyDaysSection();

  void _showInfo(BuildContext context, AppState s) {
    final tt = Theme.of(context).textTheme;
    final hint = Theme.of(context).hintColor;
    final limits = s.activeConditionMeters.where((m) => m.isUpperLimit).toList();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.verified_outlined, size: 20, color: Mq.good),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'What is a Healthy Day?',
                      style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'A logged day (any day with at least one food entry) counts as healthy only when both checks pass:',
                style: tt.bodyMedium?.copyWith(color: hint, height: 1.4),
              ),
              const SizedBox(height: 16),
              _InfoRuleRow(
                icon: Icons.local_fire_department_outlined,
                color: Mq.cyan,
                title: '1. Calories ≤ planned target',
                body:
                    'Your total calories eaten that day stay less than or equal to your planned daily target (${s.calTarget.round()} kcal currently).',
              ),
              const SizedBox(height: 12),
              _InfoRuleRow(
                icon: Icons.monitor_heart_outlined,
                color: Mq.good,
                title: '2. Health Condition Trackers in control',
                body:
                    'Every limit in your active Health Condition Trackers (such as Sugar, Saturated Fat, Cholesterol, or Sodium) stays below its control range.',
              ),
              const SizedBox(height: 14),
              if (limits.isNotEmpty) ...[
                Text(
                  'YOUR ACTIVE CONTROL LIMITS',
                  style: tt.labelSmall?.copyWith(
                    color: hint,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final m in limits)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Mq.glassSurface(ctx, darkAlpha: 12, lightAlpha: 220),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Mq.glassSubtleBorder(ctx)),
                        ),
                        child: Text(
                          '${m.condition} · ${m.label} ≤ ${fmtNum(m.target, 0)} ${m.unit}',
                          style: tt.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ] else
                Text(
                  'No condition limits are enabled right now. You can turn them on anytime under Health Condition Trackers on the Today tab.',
                  style: tt.bodySmall?.copyWith(color: hint, height: 1.4),
                ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Got it'),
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
    final tt = Theme.of(context).textTheme;
    final hint = Theme.of(context).hintColor;
    final stats = s.healthyDayStats;
    final healthy = stats.healthy;
    final logged = stats.logged;
    final ratio = logged == 0 ? 0.0 : (healthy / logged).clamp(0.0, 1.0);
    final pct = (ratio * 100).round();
    final statusColor = logged == 0
        ? Mq.accent(context)
        : (ratio >= 0.7 ? Mq.good : (ratio >= 0.4 ? Mq.ok : Mq.bad));

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'HEALTHY DAYS',
                style: tt.labelSmall?.copyWith(
                  color: hint,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _showInfo(context, s),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: hint,
                  ),
                ),
              ),
              const Spacer(),
              if (logged > 0) Pill('$pct% on track', statusColor),
            ],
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
                  '$healthy',
                  style: tt.displaySmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.2,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '/ $logged logged ${logged == 1 ? 'day' : 'days'}',
                  style: tt.titleMedium?.copyWith(
                    color: hint,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 5,
              color: statusColor,
              backgroundColor: Mq.isDark(context)
                  ? Colors.white.withAlpha(18)
                  : Colors.black.withAlpha(12),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            logged == 0
                ? 'Log your meals to start tracking healthy days.'
                : 'Days within planned calories & all condition limits under control.',
            style: tt.bodySmall?.copyWith(color: hint),
          ),
        ],
      ),
    );
  }
}

class _InfoRuleRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  const _InfoRuleRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color.withAlpha(28),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                body,
                style: tt.bodySmall?.copyWith(
                  color: Theme.of(context).hintColor,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One personal tip a day, made from the last days of food.
class _TipCard extends StatelessWidget {
  const _TipCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final accent = Mq.accent(context);
    final has = s.tipText.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 3,
              margin: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(
                color: accent.withAlpha(180),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lightbulb_outline_rounded, color: accent, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('Daily pattern tip',
                            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      if (has && !s.tipIsToday) Pill('Yesterday\'s', accent),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    has
                        ? s.tipText
                        : 'Your first personal tip appears after a few days of logging food. It is made from your own food record, one new tip each day.',
                    style: tt.bodyMedium?.copyWith(
                      height: 1.45,
                      color: Theme.of(context).colorScheme.onSurface.withAlpha(225),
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

// ----------------------------------------------------------------- weight
class _WeightCard extends StatelessWidget {
  final List<WeightEntry> weights;
  final double? target;
  const _WeightCard({required this.weights, this.target});

  Future<void> _log(BuildContext context) async {
    final s = context.read<AppState>();
    final c = TextEditingController(
        text: weights.isEmpty ? '' : fmtNum(weights.last.kg, 1));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Weight today'),
        content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'kg')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.trim())),
              child: const Text('Save')),
        ],
      ),
    );
    if (v != null && v >= 30 && v <= 250) {
      await s.logWeight(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final last = weights.isEmpty ? null : weights.last.kg;
    final first = weights.isEmpty ? null : weights.first.kg;
    final diff = (last != null && first != null && weights.length > 1) ? (last - first) : null;
    final accent = Mq.accent(context);

    double? progressToTarget;
    if (last != null && first != null && target != null && (first - target!).abs() > 0.2) {
      progressToTarget = ((first - last) / (first - target!)).clamp(0.0, 1.0);
    }

    final chartWeights = weights.length <= 3 ? weights : weights.sublist(weights.length - 3);

    var lo = chartWeights.isEmpty
        ? 0.0
        : chartWeights.map((w) => w.kg).reduce((a, b) => a < b ? a : b);
    var hi = chartWeights.isEmpty
        ? 0.0
        : chartWeights.map((w) => w.kg).reduce((a, b) => a > b ? a : b);
    if (target != null && chartWeights.isNotEmpty) {
      if (target! < lo) lo = target!;
      if (target! > hi) hi = target!;
    }

    final recent = chartWeights.reversed.toList();

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(last == null ? 'No weight logged' : '${fmtNum(last, 1)} kg',
                        style: tt.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        )),
                    if (diff != null)
                      Pill(
                        '${diff <= 0 ? '↓' : '↑'} ${fmtNum(diff.abs(), 1)} kg',
                        diff <= 0 ? Mq.good : Mq.ok,
                      ),
                  ],
                ),
                if (last != null && target != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Target ${fmtNum(target!, 1)} kg · ${fmtNum((last - target!).abs(), 1)} kg to go',
                    style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ],
              ],
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: () => _log(context),
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Log'),
          ),
        ]),
        if (progressToTarget != null) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: progressToTarget,
              minHeight: 6,
              color: Mq.good,
              backgroundColor: Mq.isDark(context)
                  ? Colors.white.withAlpha(16)
                  : Colors.black.withAlpha(12),
            ),
          ),
        ],
        if (chartWeights.length >= 2) ...[
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 112,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${fmtNum(hi, 1)}',
                          style: tt.labelSmall?.copyWith(
                            color: Theme.of(context).hintColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                      Text('${fmtNum(lo, 1)}',
                          style: tt.labelSmall?.copyWith(
                            color: Theme.of(context).hintColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      height: 112,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _SparkPainter(
                          chartWeights.map((w) => w.kg).toList(),
                          accent,
                          target,
                          Mq.isDark(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(fmtDate(chartWeights.first.day),
                            style: tt.labelSmall?.copyWith(
                              color: Theme.of(context).hintColor,
                              fontSize: 10.5,
                            )),
                        Text(fmtDate(chartWeights.last.day),
                            style: tt.labelSmall?.copyWith(
                              color: Theme.of(context).hintColor,
                              fontSize: 10.5,
                            )),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 12),
          Divider(height: 1, color: Mq.glassSubtleBorder(context)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final w in recent)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Mq.glassSurface(context, darkAlpha: 8, lightAlpha: 185),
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
        const SizedBox(height: 10),
        Text(
          'Tip: Try to log your weight once every 15 days.',
          style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withAlpha(Mq.isDark(context) ? 14 : 8),
              side: BorderSide(color: Mq.glassBorder(context)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const WeightDeepAnalyzeScreen()),
            ),
            icon: const Icon(Icons.insights_rounded, size: 17),
            label: const Text('Deep Analyze', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ]),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> v;
  final Color color;
  final double? target;
  final bool dark;
  _SparkPainter(this.v, this.color, this.target, this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    var lo = v.reduce((a, b) => a < b ? a : b);
    var hi = v.reduce((a, b) => a > b ? a : b);
    if (target != null) {
      if (target! < lo) lo = target!;
      if (target! > hi) hi = target!;
    }
    if (hi - lo < 0.5) {
      hi += 0.5;
      lo -= 0.5;
    }

    const padTop = 10.0;
    const padBottom = 12.0;
    const padH = 8.0;
    final chartW = size.width - padH * 2;
    final chartH = size.height - padTop - padBottom;
    if (chartW <= 0 || chartH <= 0) return;

    double y(double val) => padTop + (1.0 - (val - lo) / (hi - lo)) * chartH;

    // Subtle top & bottom reference hairlines
    final gridPaint = Paint()
      ..color = (dark ? Colors.white : Colors.black).withAlpha(20)
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(padH, padTop), Offset(size.width - padH, padTop), gridPaint);
    canvas.drawLine(
        Offset(padH, padTop + chartH), Offset(size.width - padH, padTop + chartH), gridPaint);

    // Dashed target weight line in emerald green
    if (target != null) {
      final ty = y(target!);
      final tp = Paint()
        ..color = Mq.good.withAlpha(135)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      const dash = 5.0;
      const gap = 4.0;
      for (var dx = padH; dx < size.width - padH; dx += dash + gap) {
        final end = (dx + dash).clamp(padH, size.width - padH);
        canvas.drawLine(Offset(dx, ty), Offset(end, ty), tp);
      }
    }

    final pts = <Offset>[
      for (var i = 0; i < v.length; i++)
        Offset(padH + chartW * i / (v.length - 1), y(v[i])),
    ];

    // Smooth horizontal cubic spline through every weight point
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final p0 = pts[i - 1];
      final p1 = pts[i];
      final dx = p1.dx - p0.dx;
      path.cubicTo(
        p0.dx + dx * 0.45,
        p0.dy,
        p0.dx + dx * 0.55,
        p1.dy,
        p1.dx,
        p1.dy,
      );
    }

    final fill = Path.from(path)
      ..lineTo(pts.last.dx, padTop + chartH)
      ..lineTo(pts.first.dx, padTop + chartH)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withAlpha(48), color.withAlpha(0)],
        ).createShader(Rect.fromLTWH(0, padTop, size.width, chartH)),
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

    // Subtle dots on earlier weights
    for (var i = 0; i < pts.length - 1; i++) {
      canvas.drawCircle(pts[i], 3.0, Paint()..color = color.withAlpha(190));
    }

    // Glowing dot on the latest weight
    canvas.drawCircle(pts.last, 7.5, Paint()..color = color.withAlpha(65));
    canvas.drawCircle(pts.last, 4.0, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) =>
      old.v != v || old.target != target || old.dark != dark || old.color != color;
}

/// One-time AI explanation of the formula, stored after the first time.
void showFormulaExplainSheet(BuildContext context) {
  final s = context.read<AppState>();
  final future = s.formulaExplanation();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        children: [
          Text('How your Goal-based formula works',
              style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          FutureBuilder<String>(
            future: future,
            builder: (c, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return MarkdownText(snap.data ?? 'Nothing to explain yet.');
            },
          ),
          const SizedBox(height: 18),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text(
                  'Any doubt about this formula? Open ArogyaCharya chat, type "Goal-based formula" and ask your doubt. It knows every step and will answer it.'),
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                      context, MaterialPageRoute(builder: (_) => const ChatScreen()));
                },
                child: const Text('Open chat'),
              ),
            ]),
          ),
        ],
      ),
    ),
  );
}
