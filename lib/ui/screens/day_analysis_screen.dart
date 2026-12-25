import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/text_utils.dart';
import '../../models/log_entry.dart';
import '../../services/coach_service.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Dedicated chronological timeline analyzing each food logged today,
/// with per-food AI advice and a highlighted turning point if the day drifted.
class DayAnalysisScreen extends StatefulWidget {
  const DayAnalysisScreen({super.key});

  @override
  State<DayAnalysisScreen> createState() => _DayAnalysisScreenState();
}

class _DayAnalysisScreenState extends State<DayAnalysisScreen> {
  bool _loading = true;
  bool _failed = false;
  DayTimelineAnalysis? _analysis;
  List<LogEntry> _logs = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final s = context.read<AppState>();
    final sorted = List<LogEntry>.from(s.todayLogs)..sort((a, b) => a.time.compareTo(b.time));
    setState(() {
      _logs = sorted;
      _loading = true;
      _failed = false;
    });
    if (sorted.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    final res = await s.analyzeTodayTimeline();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _analysis = res;
      _failed = res == null;
    });
  }

  Color _statusColor(String status) {
    if (status == 'good') return Mq.good;
    if (status == 'unhealthy') return Mq.bad;
    return Mq.ok;
  }

  String _mealTitle(String m) {
    if (m.isEmpty) return '';
    return m[0].toUpperCase() + m.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return AarogyaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
        title: const Text('Analyze My Day'),
        actions: [
          if (!_loading && _logs.isNotEmpty)
            IconButton(
              tooltip: 'Re-analyze',
              icon: const Icon(Icons.refresh),
              onPressed: _run,
            ),
        ],
      ),
      body: _logs.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No food logged today yet. Log your first meal to see your day timeline.',
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium,
                ),
              ),
            )
          : _loading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 14),
                      Text('Analyzing your day timeline...'),
                    ],
                  ),
                )
              : _failed || _analysis == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.cloud_off, size: 42),
                            const SizedBox(height: 12),
                            Text(
                              'Could not analyze your day right now. Check your connection or AI settings and try again.',
                              textAlign: TextAlign.center,
                              style: tt.bodyMedium,
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: _run,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      children: [
                        Panel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Day Overview',
                                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                              const SizedBox(height: 6),
                              Text(_analysis!.summary, style: tt.bodyMedium),
                              if (_analysis!.turningPointReason != null) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Mq.bad.withAlpha(28),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: Mq.bad.withAlpha(110)),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.trending_down, color: Mq.bad, size: 18),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Where the day drifted: ${_analysis!.turningPointReason}',
                                          style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        for (var i = 0; i < _logs.length; i++)
                          _TimelineRow(
                            entry: _logs[i],
                            step: _analysis!.steps.firstWhere(
                              (st) => st.index == i,
                              orElse: () => DayTimelineStep(
                                index: i,
                                status: _logs[i].quality == 'good'
                                    ? 'good'
                                    : (_logs[i].quality == 'bad' ? 'unhealthy' : 'okay'),
                                advice: '',
                              ),
                            ),
                            isFirst: i == 0,
                            isLast: i == _logs.length - 1,
                            statusColor: _statusColor(
                              _analysis!.steps
                                  .firstWhere(
                                    (st) => st.index == i,
                                    orElse: () => const DayTimelineStep(index: 0, status: 'okay', advice: ''),
                                  )
                                  .status,
                            ),
                            mealTitle: _mealTitle(_logs[i].meal),
                            lineColor: cs.outlineVariant,
                          ),
                      ],
                    ),
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final LogEntry entry;
  final DayTimelineStep step;
  final bool isFirst;
  final bool isLast;
  final Color statusColor;
  final String mealTitle;
  final Color lineColor;

  const _TimelineRow({
    required this.entry,
    required this.step,
    required this.isFirst,
    required this.isLast,
    required this.statusColor,
    required this.mealTitle,
    required this.lineColor,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final tp = step.isTurningPoint;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Expanded(
                  flex: 1,
                  child: isFirst ? const SizedBox.shrink() : Container(width: 2, color: lineColor),
                ),
                Container(
                  width: tp ? 16 : 12,
                  height: tp ? 16 : 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: statusColor,
                    border: tp ? Border.all(color: Colors.white, width: 2) : null,
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: isLast ? const SizedBox.shrink() : Container(width: 2, color: lineColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Panel(
                color: tp ? Mq.bad.withAlpha(24) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${fmtTime(entry.time)} · $mealTitle',
                            style: tt.labelMedium?.copyWith(color: Theme.of(context).hintColor),
                          ),
                        ),
                        if (tp)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Mq.bad,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Turning Point',
                              style: tt.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${entry.qty == 1 ? '' : '${fmtNum(entry.qty)}x '}${entry.name}',
                            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          flex: 0,
                          child: Text(
                            '${entry.kcal.round()} kcal',
                            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'P ${fmtNum(entry.protein, 1)}g · Sugar ${fmtNum(entry.sugar, 1)}g · SatFat ${fmtNum(entry.satFat, 1)}g',
                      style: tt.labelSmall?.copyWith(color: Theme.of(context).hintColor),
                    ),
                    if (step.advice.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(step.advice, style: tt.bodySmall),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
