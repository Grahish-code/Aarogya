import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/promise.dart';
import '../../state/app_state.dart';
import '../theme.dart';

/// Persistent frosted crimson reminder shown whenever an active promise has been broken.
class PromiseBanner extends StatelessWidget {
  const PromiseBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final broken = s.brokenPromises;
    if (broken.isEmpty) return const SizedBox.shrink();

    final first = broken.first;
    final dark = Mq.isDark(context);
    final left = first.daysLeft(s.now);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => showDetailsSheet(context, broken, s.now),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: Mq.bad.withAlpha(dark ? 215 : 230),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withAlpha(50), width: 1),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(35),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.warning_amber_rounded,
                          color: Colors.white, size: 17),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        broken.length == 1
                            ? 'BROKEN: No ${first.food} (${first.breakCount}x) · $left d left'
                            : '${broken.length} promises broken · No ${first.food} (${first.breakCount}x)',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(34),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'View',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static void showDetailsSheet(BuildContext context, List<Promise> broken, DateTime now) {
    final tt = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Mq.bad),
                  const SizedBox(width: 10),
                  Text('Promises broken',
                      style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 14),
              for (final p in broken)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Mq.bad.withAlpha(24),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Mq.bad.withAlpha(85)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'No ${p.food} for ${p.durationDays} days',
                              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          Text(
                            '${p.breakCount}x broken',
                            style: const TextStyle(
                                color: Mq.bad, fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Clean days: ${p.cleanDays(now)} · ${p.daysLeft(now)} days left',
                        style: tt.bodySmall,
                      ),
                      if (p.reason.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Why you promised: "${p.reason}"',
                          style: tt.bodySmall?.copyWith(fontStyle: FontStyle.italic),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                'Stays visible until the promise period ends. Stay honest with yourself.',
                style: tt.bodySmall?.copyWith(color: Theme.of(ctx).hintColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
