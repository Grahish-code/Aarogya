import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/text_utils.dart';
import '../../logic/condition_trackers.dart';
import '../../models/log_entry.dart';
import '../../models/promise.dart';
import '../../state/app_state.dart';
import '../flows.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/energy_widgets.dart';
import '../widgets/markdown_text.dart';
import '../widgets/promise_banner.dart';
import 'chat_screen.dart';
import 'day_analysis_screen.dart';
import 'log_food_sheet.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _scroll = ScrollController();
  final _coachKey = GlobalKey();
  int _lastChat = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// When a new message arrives, bring the "ArogyaCharya says" card into view.
  void _watchChat(int len) {
    if (_lastChat >= 0 && len > _lastChat) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _coachKey.currentContext;
        if (c != null && mounted) {
          Scrollable.ensureVisible(c,
              alignment: 0.0,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut);
        }
      });
    }
    _lastChat = len;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final p = s.profile;
    if (p == null) return const SizedBox.shrink();
    _watchChat(s.chat.length);
    final name = p.name.trim();
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        toolbarHeight: 62,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RichText(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              text: TextSpan(
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                children: [
                  TextSpan(
                    text: name.isEmpty ? 'Hi' : 'Hi, ',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 25,
                      fontWeight: FontWeight.w500,
                      fontStyle: FontStyle.italic,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (name.isNotEmpty)
                    TextSpan(
                      text: name,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.9,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 1),
            Text(
              '${fmtWeekday(s.now).toUpperCase()} · ${fmtDate(s.now).toUpperCase()} · AAROGYA',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).hintColor,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                    fontSize: 10.5,
                  ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: _ModernChatButton(
              onTap: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const ChatScreen())),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await s.syncSteps();
          await s.refresh();
        },
        child: ListView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          children: [
            _WhatMattersHero(s: s),
            const SizedBox(height: 16),
            const _CaloriesCard(),
            const SizedBox(height: 18),
            const _ConditionTrackersCard(),
            SectionTitle(
              'Today\'s food',
              trailing: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withAlpha(Mq.isDark(context) ? 14 : 8),
                  side: BorderSide(color: Mq.glassBorder(context)),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DayAnalysisScreen()),
                ),
                icon: const Icon(Icons.timeline_rounded, size: 14),
                label: const Text(
                  'Analyze Day',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const _MealsList(),
            const SizedBox(height: 6),
            const SectionTitle('ArogyaCharya says'),
            _CoachCard(key: _coachKey),
            const SizedBox(height: 18),
            const _StepsCard(),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- goal hero
class _HeroSlideSpec {
  final String title;
  final String body;
  final String? badge;
  final bool isBroken;
  final bool isMuted;
  final VoidCallback? onTap;
  const _HeroSlideSpec({
    required this.title,
    required this.body,
    this.badge,
    this.isBroken = false,
    this.isMuted = false,
    this.onTap,
  });
}

class _WhatMattersHero extends StatefulWidget {
  final AppState s;
  const _WhatMattersHero({required this.s});

  @override
  State<_WhatMattersHero> createState() => _WhatMattersHeroState();
}

class _WhatMattersHeroState extends State<_WhatMattersHero> with TickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final AnimationController _ambientCtrl;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  late final PageController _pageCtrl;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    _fade = CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero)
        .animate(CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOutCubic));
    _enterCtrl.forward();

    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _enterCtrl.dispose();
    _ambientCtrl.dispose();
    super.dispose();
  }

  List<_HeroSlideSpec> _buildSlides(BuildContext context, AppState s) {
    final broken = s.brokenPromises;
    final goalText = (s.profile?.why ?? '').trim();
    final hasGoal = goalText.isNotEmpty;
    final whatMatters = _HeroSlideSpec(
      title: 'What Matters',
      body: hasGoal ? goalText : 'Set your personal goal in Settings to see it here.',
      isMuted: !hasGoal,
    );

    if (broken.isEmpty) return [whatMatters];

    return [
      for (final p in broken)
        _HeroSlideSpec(
          title: 'Promise Broken',
          badge: '${p.breakCount}x · ${p.daysLeft(s.now)}d left',
          body: p.reason.isNotEmpty
              ? 'No ${p.food} — ${p.reason}'
              : 'No ${p.food} for ${p.durationDays} days · ${p.cleanDays(s.now)} clean days',
          isBroken: true,
          onTap: () => PromiseBanner.showDetailsSheet(context, broken, s.now),
        ),
      whatMatters,
    ];
  }

  Widget _buildHeroCard(
    BuildContext context,
    _HeroSlideSpec spec,
    double pulse,
  ) {
    final dark = Mq.isDark(context);
    final tt = Theme.of(context).textTheme;
    final isBroken = spec.isBroken;
    final isMuted = spec.isMuted;

    final headingColor = isBroken
        ? (dark ? const Color(0xFFFFE4E7) : const Color(0xFF9F1239))
        : (isMuted
            ? Theme.of(context).hintColor
            : (dark ? const Color(0xFFFFFFFF) : const Color(0xFF0A0A0C)));
    final dotColor = isBroken
        ? (dark ? const Color(0xFFFF6B78) : Mq.bad)
        : headingColor;
    final bodyColor = isBroken
        ? (dark ? const Color(0xFFFFD5DA) : const Color(0xFF5F1322))
        : (isMuted
            ? Theme.of(context).hintColor
            : (dark ? const Color(0xFFD6D8E0) : const Color(0xFF27272A)));

    final rimAlpha = isBroken
        ? (dark ? (95 + pulse * 45).round() : (80 + pulse * 35).round())
        : (dark ? (26 + (pulse * 22)).round() : (18 + (pulse * 14)).round());
    final sheenAlign = Alignment(-0.85 + pulse * 1.7, -1.0);

    final bgColors = isBroken
        ? (dark
            ? [
                Color.lerp(
                  const Color(0xFF421117),
                  const Color(0xFF611922),
                  pulse,
                )!
                    .withAlpha(240),
                const Color(0xFF170609).withAlpha(245),
              ]
            : [
                Color.lerp(
                  const Color(0xFFFFF1F2),
                  const Color(0xFFFFE4E6),
                  pulse,
                )!,
                const Color(0xFFFED7DA).withAlpha(242),
              ])
        : (dark
            ? [
                Color.lerp(
                  const Color(0xFF1A1A1F),
                  const Color(0xFF23232A),
                  pulse,
                )!
                    .withAlpha(235),
                const Color(0xFF0A0A0D).withAlpha(242),
              ]
            : [
                Colors.white.withAlpha(248),
                const Color(0xFFF1F1F4).withAlpha(238),
              ]);

    final borderColor = isBroken
        ? Mq.bad.withAlpha(rimAlpha)
        : (dark ? Colors.white.withAlpha(rimAlpha) : Colors.black.withAlpha(rimAlpha));

    final shadowColor = isBroken
        ? Mq.bad.withAlpha(dark ? (32 + pulse * 22).round() : 28)
        : (dark
            ? Colors.white.withAlpha((6 + pulse * 8).round())
            : Colors.black.withAlpha(12));

    final card = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: GlassBlur.subtle(18),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: sheenAlign,
                end: Alignment.bottomRight,
                colors: bgColors,
              ),
              border: Border.all(color: borderColor, width: 1),
            ),
            child: Stack(
              children: [
                Positioned(
                  top: isBroken ? 6 : -12,
                  right: 14,
                  child: IgnorePointer(
                    child: isBroken
                        ? Icon(
                            Icons.warning_amber_rounded,
                            size: 82,
                            color: Mq.bad.withAlpha((20 + pulse * 14).round()),
                          )
                        : Text(
                            '”',
                            style: TextStyle(
                              fontFamily: 'serif',
                              fontSize: 108,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              color: (dark ? Colors.white : Colors.black)
                                  .withAlpha((10 + pulse * 8).round()),
                            ),
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: Center(
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Container(
                                    width: 10 + pulse * 6,
                                    height: 10 + pulse * 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: dotColor
                                          .withAlpha(((1 - pulse) * 70 + 18).round()),
                                    ),
                                  ),
                                  Container(
                                    width: 6.5,
                                    height: 6.5,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: dotColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              spec.title,
                              style: tt.headlineSmall?.copyWith(
                                fontFamily: 'Manrope',
                                color: headingColor,
                                fontWeight: FontWeight.w700,
                                fontStyle: FontStyle.italic,
                                fontSize: 25,
                                letterSpacing: -0.5,
                                height: 1.15,
                              ),
                            ),
                          ),
                          if (spec.badge != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Mq.bad.withAlpha(dark ? 48 : 30),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Mq.bad.withAlpha(dark ? 95 : 70),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                spec.badge!,
                                style: TextStyle(
                                  color: dark ? const Color(0xFFFFD5DA) : Mq.bad,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              width: 3,
                              margin: const EdgeInsets.symmetric(vertical: 2),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(3),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: isMuted
                                      ? [
                                          Theme.of(context).hintColor.withAlpha(110),
                                          Theme.of(context).hintColor.withAlpha(30),
                                        ]
                                      : [
                                          dotColor,
                                          dotColor.withAlpha(65),
                                        ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Text(
                                spec.body,
                                style: tt.titleMedium?.copyWith(
                                  fontFamily: 'Manrope',
                                  color: bodyColor,
                                  fontWeight: FontWeight.w500,
                                  fontStyle: FontStyle.italic,
                                  fontSize: 18.5,
                                  letterSpacing: 0,
                                  height: 1.45,
                                ),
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
        ),
      ),
    );

    if (spec.onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: spec.onTap,
        child: card,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slides = _buildSlides(context, widget.s);
    final activeIdx = _page >= slides.length ? 0 : _page;
    final dark = Mq.isDark(context);

    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: AnimatedBuilder(
          animation: _ambientCtrl,
          builder: (context, _) {
            final pulse = Curves.easeInOut.transform(_ambientCtrl.value);
            if (slides.length == 1) {
              return _buildHeroCard(context, slides.first, pulse);
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  children: [
                    // Responsive height sizer so all carousel slides match the tallest slide
                    for (final s in slides)
                      Visibility(
                        visible: false,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: IgnorePointer(child: _buildHeroCard(context, s, 0.5)),
                      ),
                    Positioned.fill(
                      child: PageView.builder(
                        controller: _pageCtrl,
                        itemCount: slides.length,
                        onPageChanged: (i) => setState(() => _page = i),
                        itemBuilder: (_, i) => _buildHeroCard(context, slides[i], pulse),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < slides.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        height: 6,
                        width: i == activeIdx ? 20 : 6,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: i == activeIdx
                              ? (slides[i].isBroken
                                  ? Mq.bad
                                  : (dark ? Colors.white : Colors.black))
                              : (dark
                                  ? Colors.white.withAlpha(55)
                                  : Colors.black.withAlpha(45)),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ModernChatButton extends StatelessWidget {
  final VoidCallback onTap;
  const _ModernChatButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Mq.isDark(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF0E0E11) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Mq.glassBorder(context)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AarogyaAiMark(size: 19, color: cs.onSurface),
              const SizedBox(width: 7),
              Text(
                'Ask',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.1,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- calories
class _CaloriesCard extends StatelessWidget {
  const _CaloriesCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = s.totals;
    final left = s.remaining;
    final over = left < 0;
    final tt = Theme.of(context).textTheme;
    final carbsTarget = s.targets?.carbs ?? 0;
    final fatTarget = s.targets?.fat ?? 0;
    final sugarMax = s.targets?.sugarMax ?? 30;
    String pct(double v) => '${(v * 100).round()}%';

    Widget macroTile(String label, double cur, double tgt, {Color? barColor, bool isCap = false}) {
      final accent = barColor ?? Mq.accent(context);
      final frac = tgt <= 0 ? 0.0 : (cur / tgt).clamp(0.0, 1.0).toDouble();
      final rem = tgt - cur;
      final sub = tgt <= 0
          ? ''
          : (rem >= 0
              ? (isCap ? '${rem.round()}g under' : '${rem.round()}g left')
              : '+${(-rem).round()}g over');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(
                    color: Theme.of(context).hintColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (sub.isNotEmpty) ...[
                const SizedBox(width: 4),
                Flexible(
                  flex: 0,
                  child: Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: rem < 0 && isCap ? Mq.bad : Theme.of(context).hintColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          RichText(
            text: TextSpan(
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              children: [
                TextSpan(text: '${cur.round()}g'),
                TextSpan(
                  text: ' / ${tgt.round()}g',
                  style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 4.5,
              color: accent,
              backgroundColor: Mq.isDark(context)
                  ? Colors.white.withAlpha(16)
                  : Colors.black.withAlpha(12),
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('CALORIES TODAY',
                      style: tt.labelSmall?.copyWith(
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).hintColor,
                      )),
                  Pill(
                    over ? '${(-left).round()} over' : '${left.round()} left',
                    over ? Mq.bad : Mq.good,
                  ),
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
                      '${t.kcal.round()}',
                      style: tt.displaySmall?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.0,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '/ ${s.budget.round()} kcal',
                      style: tt.titleSmall?.copyWith(
                        color: Theme.of(context).hintColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s.exerciseBurned > 0
                    ? 'Base ${s.calTarget.round()} + workout credit'
                    : 'Daily target ${s.calTarget.round()} kcal',
                style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
              ),
            ]),
          ),
          const SizedBox(width: 14),
          CalorieRing(eaten: t.kcal, budget: s.budget, size: 96),
        ]),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(
            child: macroTile('Protein', t.protein, s.proteinTarget, barColor: Mq.good),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: macroTile('Carbs', t.carbs, carbsTarget, barColor: Mq.cyan),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: macroTile('Healthy Fat', t.fat, fatTarget, barColor: Mq.indigo),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: macroTile(
              'Sugar (Max)',
              t.sugar,
              sugarMax,
              barColor: t.sugar > sugarMax ? Mq.bad : Mq.ok,
              isCap: true,
            ),
          ),
        ]),
        const SizedBox(height: 20),
        Row(
          children: [
            Text('Calorie quality', style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(
              '${t.kcal.round()} kcal',
              style: tt.labelSmall?.copyWith(color: Theme.of(context).hintColor),
            ),
          ],
        ),
        const SizedBox(height: 7),
        QualityBar(good: t.good, ok: t.ok, bad: t.bad),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 4, children: [
          LegendDot(color: Mq.good, text: 'Good ${t.good.round()} (${pct(t.goodShare)})'),
          LegendDot(color: Mq.ok, text: 'Okay ${t.ok.round()} (${pct(t.okShare)})'),
          LegendDot(color: Mq.bad, text: 'Bad ${t.bad.round()} (${pct(t.badShare)})'),
        ]),
      ]),
    );
  }
}

// --------------------------------------------------- health condition meters
class _ConditionTrackersCard extends StatelessWidget {
  const _ConditionTrackersCard();

  Future<void> _openPicker(BuildContext context, AppState s) async {
    final draft = Set<String>.from(s.trackedMeters);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final tt = Theme.of(ctx).textTheme;
          final cs = Theme.of(ctx).colorScheme;
          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              minChildSize: 0.45,
              maxChildSize: 0.92,
              builder: (_, ctrl) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Health Condition Trackers',
                            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(
                          'Pick the health conditions you want to monitor. Every food you log automatically updates these meters, and your AI coach uses them to warn you early.\n\nTap a condition to track all its key nutrients, or pick individual nutrients inside it.',
                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      controller: ctrl,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      children: [
                        for (final g in ConditionTrackers.groups) ...[
                          Builder(builder: (_) {
                            final allIds = g.options.map((o) => o.id).toList();
                            final count = allIds.where(draft.contains).length;
                            final bool? groupVal = count == 0
                                ? false
                                : (count == allIds.length ? true : null);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              elevation: 0,
                              color: cs.surfaceContainerLow,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CheckboxListTile(
                                      tristate: true,
                                      value: groupVal,
                                      title: Text(g.title,
                                          style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                                      subtitle: Text(g.subtitle, style: tt.bodySmall),
                                      controlAffinity: ListTileControlAffinity.leading,
                                      onChanged: (_) => setSheetState(() {
                                        if (count == allIds.length) {
                                          draft.removeAll(allIds);
                                        } else {
                                          draft.addAll(allIds);
                                        }
                                      }),
                                    ),
                                    for (final opt in g.options)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 24),
                                        child: CheckboxListTile(
                                          dense: true,
                                          value: draft.contains(opt.id),
                                          title: Text(
                                            '${opt.label} (${opt.isUpperLimit ? 'daily limit in ${opt.unit}' : 'daily goal in ${opt.unit}'})',
                                            style: tt.bodyMedium,
                                          ),
                                          controlAffinity: ListTileControlAffinity.leading,
                                          onChanged: (v) => setSheetState(() {
                                            if (v == true) {
                                              draft.add(opt.id);
                                            } else {
                                              draft.remove(opt.id);
                                            }
                                          }),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          await s.setTrackedMeters(draft);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('Save Trackers'),
                        ),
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
  }

  static IconData _iconForGroup(String id) {
    switch (id) {
      case 'diabetes':
        return Icons.water_drop_outlined;
      case 'cholesterol':
        return Icons.favorite_outline_rounded;
      case 'bp':
        return Icons.speed_rounded;
      case 'hair_health':
        return Icons.face_retouching_natural;
      case 'skin_acne':
        return Icons.spa_outlined;
      case 'fatty_liver':
        return Icons.medical_services_outlined;
      default:
        return Icons.monitor_heart_outlined;
    }
  }

  static double _extractPartVal(String key, MealPart p) {
    switch (key) {
      case 'sugar':
        return p.sugar;
      case 'fiber':
        return p.fiber;
      case 'cholesterol':
        return p.cholesterol;
      case 'sat_fat':
        return p.satFat;
      case 'sodium':
        return p.sodium;
      case 'iron':
        return p.iron;
      case 'zinc':
        return p.zinc;
      case 'protein':
        return p.protein;
      default:
        return 0;
    }
  }

  static double _extractEntryVal(String key, LogEntry e) {
    switch (key) {
      case 'sugar':
        return e.sugar;
      case 'fiber':
        return e.fiber;
      case 'cholesterol':
        return e.cholesterol;
      case 'sat_fat':
        return e.satFat;
      case 'sodium':
        return e.sodium;
      case 'iron':
        return e.iron;
      case 'zinc':
        return e.zinc;
      case 'protein':
        return e.protein;
      default:
        return 0;
    }
  }

  static List<_NutrientSpike> _contributorsFor(AppState s, ConditionMeter meter) {
    final key = meter.id.split(':').last;
    final list = <_NutrientSpike>[];
    for (final e in s.todayLogs) {
      if (e.parts.isNotEmpty) {
        for (final p in e.parts) {
          final v = _extractPartVal(key, p);
          if (v > 0.01) {
            final qtyPrefix = p.qty == 1 ? '' : '${fmtNum(p.qty)}x ';
            list.add(_NutrientSpike(
              name: '$qtyPrefix${p.name}',
              meal: e.meal,
              time: e.time,
              amount: v,
              kcal: p.kcal,
            ));
          }
        }
      } else {
        final v = _extractEntryVal(key, e);
        if (v > 0.01) {
          final qtyPrefix = e.qty == 1 ? '' : '${fmtNum(e.qty)}x ';
          list.add(_NutrientSpike(
            name: '$qtyPrefix${e.name}',
            meal: e.meal,
            time: e.time,
            amount: v,
            kcal: e.kcal,
          ));
        }
      }
    }
    list.sort((a, b) => b.amount.compareTo(a.amount));
    return list;
  }

  Future<void> _openBreakdown(
      BuildContext context, AppState s, ConditionGroupSummary g) async {
    if (g.meters.isEmpty) return;
    // Default to the highest-risk upper-limit meter (or highest fraction meter).
    var initialIdx = 0;
    var bestScore = -1.0;
    for (var i = 0; i < g.meters.length; i++) {
      final m = g.meters[i];
      final score = (m.isUpperLimit ? 1.0 : 0.0) + m.fraction;
      if (score > bestScore) {
        bestScore = score;
        initialIdx = i;
      }
    }

    String subtitle = '';
    for (final def in ConditionTrackers.groups) {
      if (def.id == g.groupId) {
        subtitle = def.subtitle;
        break;
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        var selectedIdx = initialIdx;
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            final tt = Theme.of(ctx).textTheme;
            final m = g.meters[selectedIdx];
            final decimals = m.unit == 'mg' ? 0 : 1;
            final statusColor =
                m.exceeded ? Mq.bad : (m.nearLimit ? Mq.ok : (m.isUpperLimit ? Mq.good : Mq.accent(ctx)));
            final spikes = _contributorsFor(s, m);
            final top = spikes.isEmpty ? null : spikes.first;
            final totalToday = spikes.fold<double>(0, (sum, x) => sum + x.amount);

            return SafeArea(
              child: DraggableScrollableSheet(
                expand: false,
                initialChildSize: 0.72,
                minChildSize: 0.45,
                maxChildSize: 0.92,
                builder: (_, ctrl) => ListView(
                  controller: ctrl,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: statusColor.withAlpha(26),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: statusColor.withAlpha(70)),
                          ),
                          child: Icon(_iconForGroup(g.groupId), color: statusColor, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(g.title,
                                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                              if (subtitle.isNotEmpty)
                                Text(subtitle,
                                    style: tt.bodySmall?.copyWith(
                                        color: Theme.of(ctx).hintColor)),
                            ],
                          ),
                        ),
                        Pill(
                          g.exceeded
                              ? 'Over limit'
                              : (g.nearLimit
                                  ? 'Near limit'
                                  : (g.hasUpperLimit
                                      ? 'Safe'
                                      : '${(g.progress * 100).round()}% goal')),
                          g.exceeded ? Mq.bad : (g.nearLimit ? Mq.ok : Mq.good),
                        ),
                      ],
                    ),
                    if (g.meters.length > 1) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (var i = 0; i < g.meters.length; i++)
                            ChoiceChip(
                              label: Text(g.meters[i].label),
                              selected: selectedIdx == i,
                              onSelected: (_) => setSheet(() => selectedIdx = i),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Mq.glassSurface(ctx, darkAlpha: 12, lightAlpha: 210),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Mq.glassBorder(ctx)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${m.label} today',
                                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              Text(
                                '${fmtNum(m.current, decimals)} / ${fmtNum(m.target, 0)} ${m.unit}',
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: LinearProgressIndicator(
                              value: m.fraction,
                              minHeight: 7,
                              color: statusColor,
                              backgroundColor: Mq.isDark(ctx)
                                  ? Colors.white.withAlpha(18)
                                  : Colors.black.withAlpha(14),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            m.isUpperLimit
                                ? (m.current > m.target
                                    ? 'Over daily cap by ${fmtNum(m.current - m.target, decimals)} ${m.unit}'
                                    : '${fmtNum(m.target - m.current, decimals)} ${m.unit} remaining below daily limit')
                                : (m.current >= m.target
                                    ? 'Daily goal reached'
                                    : '${fmtNum(m.target - m.current, decimals)} ${m.unit} more to reach daily target'),
                            style: tt.bodySmall?.copyWith(color: Theme.of(ctx).hintColor),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (top != null) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: (m.isUpperLimit ? Mq.bad : Mq.good).withAlpha(22),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: (m.isUpperLimit ? Mq.bad : Mq.good).withAlpha(80),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              m.isUpperLimit
                                  ? Icons.trending_up_rounded
                                  : Icons.bolt_rounded,
                              color: m.isUpperLimit ? Mq.bad : Mq.good,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.isUpperLimit
                                        ? 'BIGGEST ${m.label.toUpperCase()} SPIKE TODAY'
                                        : 'TOP ${m.label.toUpperCase()} SOURCE TODAY',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.7,
                                      color: m.isUpperLimit ? Mq.bad : Mq.good,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    top.name,
                                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  Text(
                                    '${fmtNum(top.amount, decimals)} ${m.unit}'
                                    '${totalToday > 0 ? ' (${(top.amount / totalToday * 100).round()}% of today\'s ${m.label.toLowerCase()})' : ''}'
                                    ' · ${top.meal} at ${fmtTime(top.time)}',
                                    style: tt.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text(
                      m.isUpperLimit
                          ? 'FOODS CAUSING THE MOST ${m.label.toUpperCase()} TODAY'
                          : 'TOP ${m.label.toUpperCase()} CONTRIBUTORS TODAY',
                      style: tt.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: Theme.of(ctx).hintColor,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (spikes.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Mq.glassSurface(ctx, darkAlpha: 8, lightAlpha: 185),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Mq.glassSubtleBorder(ctx)),
                        ),
                        child: Text(
                          s.todayLogs.isEmpty
                              ? 'Log a meal today to see which foods drive your ${m.label.toLowerCase()}.'
                              : 'None of the foods logged today had measurable ${m.label.toLowerCase()}.',
                          style: tt.bodySmall?.copyWith(color: Theme.of(ctx).hintColor),
                        ),
                      )
                    else
                      for (var i = 0; i < spikes.length; i++) ...[
                        Builder(builder: (_) {
                          final sp = spikes[i];
                          final share = totalToday <= 0
                              ? 0.0
                              : (sp.amount / totalToday).clamp(0.0, 1.0);
                          final barCol = m.isUpperLimit
                              ? (i == 0 ? Mq.bad : Mq.ok)
                              : Mq.good;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Mq.glassSurface(ctx, darkAlpha: 10, lightAlpha: 210),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Mq.glassSubtleBorder(ctx)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 24,
                                      height: 24,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: barCol.withAlpha(24),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '#${i + 1}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: barCol,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(sp.name,
                                              style: const TextStyle(fontWeight: FontWeight.w700)),
                                          Text(
                                            '${sp.meal} · ${fmtTime(sp.time)} · ${sp.kcal.round()} kcal',
                                            style: tt.labelSmall
                                                ?.copyWith(color: Theme.of(ctx).hintColor),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '+${fmtNum(sp.amount, decimals)} ${m.unit}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: barCol,
                                          ),
                                        ),
                                        Text(
                                          '${(share * 100).round()}% share',
                                          style: tt.labelSmall
                                              ?.copyWith(color: Theme.of(ctx).hintColor),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: share,
                                    minHeight: 4.5,
                                    color: barCol,
                                    backgroundColor: Mq.isDark(ctx)
                                        ? Colors.white.withAlpha(16)
                                        : Colors.black.withAlpha(12),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final p = s.profile;
    if (p == null) return const SizedBox.shrink();
    final groups = s.activeConditionGroups;
    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(
          children: [
            Icon(Icons.monitor_heart_outlined,
                size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Health Condition Trackers',
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () => _openPicker(context, s),
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: Text(groups.isEmpty ? 'Add' : 'Manage'),
            ),
          ],
        ),
        if (groups.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Monitor Diabetes, Cholesterol, Blood Pressure, Hair Health, Skin, or Fatty Liver automatically from your food log.',
            style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor, height: 1.4),
          ),
        ] else ...[
          const SizedBox(height: 10),
          for (var idx = 0; idx < groups.length; idx++) ...[
            if (idx > 0)
              Divider(height: 20, color: Mq.glassSubtleBorder(context)),
            Builder(builder: (context) {
              final g = groups[idx];
              final statusColor =
                  g.exceeded ? Mq.bad : (g.nearLimit ? Mq.ok : Mq.good);

              // Pick focus meter for compact card preview; tap opens full breakdown
              ConditionMeter? focusMeter;
              for (final m in g.meters) {
                if (focusMeter == null ||
                    (m.isUpperLimit && !focusMeter.isUpperLimit) ||
                    (m.isUpperLimit == focusMeter.isUpperLimit &&
                        m.fraction > focusMeter.fraction)) {
                  focusMeter = m;
                }
              }
              final topSpike = focusMeter == null
                  ? const <_NutrientSpike>[]
                  : _contributorsFor(s, focusMeter);
              final focusDec = focusMeter?.unit == 'mg' ? 0 : 1;

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openBreakdown(context, s, g),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(_iconForGroup(g.groupId),
                              size: 17, color: statusColor),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(g.title,
                                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          ),
                          Pill(
                            g.exceeded
                                ? 'Over limit'
                                : (g.nearLimit
                                    ? 'Near limit'
                                    : (g.hasUpperLimit
                                        ? 'Safe'
                                        : '${(g.progress * 100).round()}%')),
                            statusColor,
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right_rounded,
                              size: 17, color: Theme.of(context).hintColor),
                        ],
                      ),
                      if (focusMeter != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${focusMeter.label}: ${fmtNum(focusMeter.current, focusDec)} / ${fmtNum(focusMeter.target, 0)} ${focusMeter.unit}',
                                style: tt.bodySmall?.copyWith(
                                  color: Theme.of(context).hintColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (topSpike.isNotEmpty)
                              Text(
                                '${focusMeter.isUpperLimit ? 'Peak' : 'Top'}: ${topSpike.first.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.labelSmall?.copyWith(
                                  color: focusMeter.isUpperLimit ? Mq.bad : Mq.good,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: focusMeter.fraction,
                            minHeight: 4.5,
                            color: statusColor,
                            backgroundColor: Mq.isDark(context)
                                ? Colors.white.withAlpha(16)
                                : Colors.black.withAlpha(12),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ]),
    );
  }
}

class _NutrientSpike {
  final String name;
  final String meal;
  final DateTime time;
  final double amount;
  final double kcal;

  const _NutrientSpike({
    required this.name,
    required this.meal,
    required this.time,
    required this.amount,
    required this.kcal,
  });
}

// ------------------------------------------------------------------ steps
class _StepsCard extends StatelessWidget {
  const _StepsCard();

  Future<void> _manual(BuildContext context, AppState s) async {
    final c = TextEditingController(text: s.steps > 0 ? '${s.steps}' : '');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Steps today'),
        content: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Total steps so far')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(c.text.trim())),
              child: const Text('Save')),
        ],
      ),
    );
    if (v != null && v >= 0 && v < 200000) await s.setManualSteps(v);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final goal = s.plan.stepGoal;
    final frac = goal <= 0 ? 0.0 : (s.steps / goal).clamp(0.0, 1.0).toDouble();
    final hasData = s.todaySteps != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Divider(height: 24, thickness: 0.6, color: Mq.glassSubtleBorder(context)),
        Row(children: [
          Icon(Icons.directions_walk_rounded,
              size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Activity & Steps',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
          Text('${(frac * 100).round()}% of $goal',
              style: tt.labelMedium?.copyWith(color: Theme.of(context).hintColor)),
          if (s.stepsAllowed)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Refresh steps',
              icon: const Icon(Icons.refresh_rounded, size: 19),
              onPressed: () => s.syncSteps(),
            ),
        ]),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('${s.steps}',
                style: tt.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                  fontFeatures: const [FontFeature.tabularFigures()],
                )),
            const SizedBox(width: 6),
            Text('steps today',
                style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: frac,
            minHeight: 6,
            color: Mq.accent(context),
            backgroundColor: Mq.isDark(context)
                ? Colors.white.withAlpha(16)
                : Colors.black.withAlpha(12),
          ),
        ),
        const SizedBox(height: 16),
        if (hasData)
          Wrap(spacing: 22, runSpacing: 10, children: [
            _Stat('Distance', '${fmtNum(s.stepKm, 1)} km'),
            _Stat('Step burn', '${s.stepsBurned.round()} kcal'),
            if (s.exerciseBurned > 0) _Stat('Workouts', '${s.exerciseBurned.round()} kcal'),
            _Stat('Net today', '${s.netKcal.round()} kcal'),
          ]),
        if (!s.stepsAllowed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 8, children: [
              FilledButton.tonal(
                onPressed: () async {
                  final ok = await s.connectHealth();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text(
                            'Could not connect. Install Health Connect and allow Steps for Aarogya.')));
                  }
                },
                child: const Text('Connect step tracking'),
              ),
              TextButton(
                  onPressed: () => _manual(context, s), child: const Text('Enter manually')),
            ]),
          ),
        if (s.stepsAllowed && !hasData)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(
                onPressed: () => _manual(context, s), child: const Text('Enter steps manually')),
          ),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  const _Stat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: tt.labelSmall?.copyWith(color: Theme.of(context).hintColor)),
      const SizedBox(height: 2),
      Text(value, style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
    ]);
  }
}

// ------------------------------------------------------------------ coach
class _CoachCard extends StatelessWidget {
  const _CoachCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final m = s.lastCoachMessage;
    final label = m == null ? '' : sourceLabel(m.source);
    final cs = Theme.of(context).colorScheme;
    return Panel(
      onTap: () =>
          Navigator.push(context, MaterialPageRoute(builder: (_) => const ChatScreen())),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: cs.onSurface.withAlpha(Mq.isDark(context) ? 18 : 12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: AarogyaAiMark(size: 18, color: cs.onSurface),
          ),
          const SizedBox(width: 10),
          const Text('ArogyaCharya', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const Spacer(),
          if (label.isNotEmpty) Pill(label, Mq.accent(context)),
        ]),
        const SizedBox(height: 10),
        if (s.busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(4)),
              child: LinearProgressIndicator(minHeight: 3),
            ),
          ),
        MarkdownText(
          m?.text ??
              'Tell me what you eat in the box below, for example "2 roti, dal, 1 cup chai". Say "craving hot chocolate" when temptation hits, and I will talk you through it.',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              'Continue conversation',
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: Mq.accent(context), fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_forward_rounded, size: 14, color: Mq.accent(context)),
          ],
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ meals
class _MealsList extends StatefulWidget {
  const _MealsList();

  @override
  State<_MealsList> createState() => _MealsListState();
}

class _MealsListState extends State<_MealsList> {
  static String _defaultMealFor(DateTime now) {
    final m = now.hour * 60 + now.minute;
    if (m >= 6 * 60 && m <= 11 * 60) return 'breakfast';
    if (m > 11 * 60 && m <= 15 * 60) return 'lunch';
    if (m > 15 * 60 && m <= 19 * 60) return 'snack';
    if (m > 19 * 60 && m <= 23 * 60) return 'dinner';
    return 'snack';
  }

  late String _filter = _defaultMealFor(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final allLogs = s.todayLogs.reversed.toList();
    final filtered = _filter == 'all'
        ? allLogs
        : allLogs.where((e) => e.meal == _filter).toList();
    final tt = Theme.of(context).textTheme;

    double mealKcal(String meal) => allLogs
        .where((e) => e.meal == meal)
        .fold(0.0, (sum, e) => sum + e.kcal);

    const mealTabs = [
      ('breakfast', 'Breakfast'),
      ('lunch', 'Lunch'),
      ('snack', 'Snack'),
      ('dinner', 'Dinner'),
      ('all', 'All'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final t in mealTabs)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Builder(builder: (context) {
                    final k = t.$1 == 'all' ? s.totals.kcal : mealKcal(t.$1);
                    final label = k > 0 ? '${t.$2} · ${k.round()}' : t.$2;
                    return ChoiceChip(
                      label: Text(label),
                      selected: _filter == t.$1,
                      onSelected: (_) => setState(() => _filter = t.$1),
                    );
                  }),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.restaurant_outlined, color: Theme.of(context).hintColor, size: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _filter == 'all'
                        ? 'Nothing logged yet today.'
                        : 'Nothing logged for $_filter.',
                    style: tt.bodyMedium?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => showLogFoodSheet(
                    context,
                    initialMeal: _filter == 'all' ? null : _filter,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: Text(_filter == 'all' ? 'Add' : 'Add $_filter'),
                ),
              ],
            ),
          )
        else
          Column(children: [
            for (var i = 0; i < filtered.length; i++) ...[
              if (i > 0)
                Divider(
                    height: 1,
                    thickness: 0.6,
                    indent: 24,
                    endIndent: 8,
                    color: Mq.glassSubtleBorder(context)),
              _MealRow(filtered[i]),
            ],
          ]),
      ],
    );
  }
}

class _MealRow extends StatelessWidget {
  final LogEntry e;
  const _MealRow(this.e);

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final qColor = Mq.quality(e.quality);
    final tt = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: e.parts.isEmpty ? null : () => showMealDetail(context, e),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(shape: BoxShape.circle, color: qColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${e.parts.length > 1 || e.qty == 1 ? '' : '${fmtNum(e.qty)}x '}${e.name}',
                    style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${e.meal.toUpperCase()} · ${fmtTime(e.time)} · ${e.parts.length > 1 ? '${e.parts.length} items, tap for breakdown' : 'P ${e.protein.round()}g · C ${e.carbs.round()}g'}${e.estimated ? ' · est.' : ''}',
                    style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (e.promiseId != null)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.warning_amber_rounded, color: Mq.bad, size: 16),
              ),
            Text('${e.kcal.round()} kcal',
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(width: 2),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.close_rounded, size: 17),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    scrollable: true,
                    title: const Text('Remove this entry?'),
                    content: Text(e.promiseId != null
                        ? 'This entry broke a promise. Removing it also undoes that break.'
                        : e.name),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Keep')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Remove')),
                    ],
                  ),
                );
                if (ok == true) await s.deleteLog(e);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class FoodQualityText {
  static String of(String q) => q == 'good' ? 'good' : (q == 'bad' ? 'bad' : 'okay');
}
