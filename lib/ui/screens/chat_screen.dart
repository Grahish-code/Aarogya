import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../models/misc.dart';
import '../../state/app_state.dart';
import '../flows.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/markdown_text.dart';
import '../widgets/message_bar.dart';
import '../widgets/promise_banner.dart';
import 'day_analysis_screen.dart';

/// Full conversation history with ArogyaCharya.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scroll = ScrollController();

  /// Food-log confirmations ("Logged ...", the per-food lines and the "Today:"
  /// line) are not shown in the conversation; the Today page shows the food.
  /// Notes after them (warnings, estimates, advice) are kept.
  static String _withoutLogged(String t) {
    final out = <String>[];
    for (final l in t.split('\n')) {
      final x = l.trimLeft();
      if (x.startsWith('Logged ') || x.startsWith('Logged:')) continue;
      if (x.startsWith('Today: ')) continue;
      if (x.startsWith('- ') && x.contains(' kcal')) continue;
      out.add(l);
    }
    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  static String _dayLabel(DateTime d) {
    final now = DateTime.now();
    if (sameDay(d, now)) return 'Today';
    if (sameDay(d, addDays(dayStart(now), -1))) return 'Yesterday';
    final diff = dayStart(now).difference(dayStart(d)).inDays;
    if (diff < 7) return fmtWeekday(d);
    return '${fmtDate(d)} ${d.year}';
  }

  /// Messages and day headers.
  List<Object> _items(List<ChatMessage> chat) {
    final out = <Object>[];
    DateTime? last;
    for (final m in chat) {
      final text = m.isUser ? m.text : _withoutLogged(m.text);
      if (text.isEmpty) continue;
      if (last == null || !sameDay(last, m.time)) {
        out.add(m.time);
        last = m.time;
      }
      out.add(_Shown(m, text));
    }
    return out;
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final dark = Mq.isDark(context);
    _toBottom();
    final items = _items(s.chat);
    return AarogyaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'AarogyaCharya',
                maxLines: 1,
                softWrap: false,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              Text(
                'Personal Diet Coach',
                maxLines: 1,
                softWrap: false,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).hintColor,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'analyze') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DayAnalysisScreen()),
                  );
                } else if (v == 'clear') {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      scrollable: true,
                      title: const Text('Clear the conversation?'),
                      content: const Text('Your food log, promises and progress are not affected.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
                      ],
                    ),
                  );
                  if (ok == true) await s.clearChat();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'analyze',
                  child: Row(
                    children: [
                      Icon(Icons.timeline_rounded, size: 19),
                      SizedBox(width: 10),
                      Text('Analyze Day'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'clear',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded, size: 19),
                      SizedBox(width: 10),
                      Text('Clear conversation'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(children: [
          const PromiseBanner(),
          Expanded(
            child: items.isEmpty
                ? _EmptyChatView(
                    name: (s.profile?.name ?? '').trim(),
                    onPrompt: (prompt) => s.processMessage(prompt),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final it = items[i];
                      if (it is DateTime) {
                        return Center(
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                            decoration: BoxDecoration(
                              color: Mq.glassSurface(context, darkAlpha: 20, lightAlpha: 185),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Mq.glassSubtleBorder(context)),
                            ),
                            child: Text(_dayLabel(it),
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(fontWeight: FontWeight.w800)),
                          ),
                        );
                      }
                      final sh = it as _Shown;
                      final m = sh.m;
                      final mine = m.isUser;
                      final label = sourceLabel(m.source);
                      final bubbleRadius = BorderRadius.circular(18);
                      return Align(
                        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                              maxWidth: MediaQuery.of(context).size.width * 0.84),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: ClipRRect(
                              borderRadius: bubbleRadius,
                              child: BackdropFilter(
                                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 9),
                                  decoration: BoxDecoration(
                                    color: mine
                                        ? (dark
                                            ? Colors.white.withAlpha(26)
                                            : Colors.black.withAlpha(16))
                                        : (dark
                                            ? const Color(0xFF0E0E11).withAlpha(230)
                                            : Colors.white.withAlpha(238)),
                                    borderRadius: bubbleRadius,
                                    border: Border.all(
                                      width: 1,
                                      color: mine
                                          ? (dark
                                              ? Colors.white.withAlpha(55)
                                              : Colors.black.withAlpha(35))
                                          : Mq.glassBorder(context),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      MarkdownText(sh.text, selectable: true),
                                      const SizedBox(height: 5),
                                      Text(
                                        '${fmtTime(m.time)}${label.isEmpty ? '' : ' · $label'}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(color: Theme.of(context).hintColor),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          // In the body (not bottomNavigationBar) so the keyboard lifts it cleanly.
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom > 0 ? 4 : 10,
              ),
              child: const MessageBar(showQuickPrompts: true),
            ),
          ),
        ]),
      ),
    );
  }
}

class _EmptyChatView extends StatelessWidget {
  final String name;
  final ValueChanged<String> onPrompt;
  const _EmptyChatView({required this.name, required this.onPrompt});

  static const _starters = [
    (
      icon: Icons.analytics_outlined,
      prompt: 'How am I doing today?',
      hint: 'Check calories, protein & limits',
    ),
    (
      icon: Icons.restaurant_outlined,
      prompt: 'Suggest a high-protein dinner',
      hint: 'Meals tailored to your remaining budget',
    ),
    (
      icon: Icons.bolt_outlined,
      prompt: 'Explain my calorie target',
      hint: 'See the math behind your daily plan',
    ),
    (
      icon: Icons.spa_outlined,
      prompt: 'Craving something sweet right now',
      hint: 'Smart low-sugar swaps before you slip',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    final tt = Theme.of(context).textTheme;
    final hint = Theme.of(context).hintColor;
    final cs = Theme.of(context).colorScheme;
    final first = name.isEmpty ? '' : name.split(RegExp(r'\s+')).first;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Subtle monochrome frosted emblem
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: dark
                      ? [Colors.white.withAlpha(34), Colors.white.withAlpha(10)]
                      : [Colors.white, Colors.black.withAlpha(10)],
                ),
                border: Border.all(color: Mq.glassBorder(context)),
              ),
              child: Center(child: AarogyaAiMark(size: 24, color: cs.onSurface)),
            ),
            const SizedBox(height: 16),
            RichText(
              text: TextSpan(
                style: TextStyle(color: cs.onSurface),
                children: [
                  TextSpan(
                    text: first.isEmpty ? 'Ask ' : 'Hey $first, ',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 27,
                      fontWeight: FontWeight.w500,
                      fontStyle: FontStyle.italic,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  TextSpan(
                    text: first.isEmpty ? 'AarogyaCharya' : 'what’s on your plate?',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.7,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Log meals naturally, talk through a craving, or ask how today affects your goal.',
              style: tt.bodyMedium?.copyWith(color: hint, height: 1.45),
            ),
            const SizedBox(height: 22),
            Text(
              'TRY ASKING',
              style: tt.labelSmall?.copyWith(
                color: hint,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < _starters.length; i++) ...[
              _EmptyPromptTile(
                icon: _starters[i].icon,
                title: _starters[i].prompt,
                subtitle: _starters[i].hint,
                onTap: () => onPrompt(_starters[i].prompt),
              ),
              if (i < _starters.length - 1) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyPromptTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _EmptyPromptTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? [Colors.white.withAlpha(14), Colors.white.withAlpha(5)]
                  : [Colors.white.withAlpha(235), Colors.white.withAlpha(175)],
            ),
            border: Border.all(color: Mq.glassSubtleBorder(context)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: cs.onSurface.withAlpha(dark ? 16 : 10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: cs.onSurface.withAlpha(220)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: tt.bodySmall?.copyWith(color: hint, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.north_east_rounded, size: 16, color: hint),
            ],
          ),
        ),
      ),
    );
  }
}

class _Shown {
  final ChatMessage m;
  final String text;
  const _Shown(this.m, this.text);
}
