import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/message_bar.dart';
import 'dashboard_screen.dart';
import 'progress_screen.dart';
import 'promises_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askHealth());
  }

  Future<void> _askHealth() async {
    final s = context.read<AppState>();
    if (s.stepsAllowed || s.prefs.getBool('health_asked') == true || !mounted) return;
    await s.prefs.setBool('health_asked', true);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Mq.accent(ctx).withAlpha(28),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.directions_walk_rounded, color: Mq.accent(ctx), size: 20),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Text('Count steps automatically?')),
          ],
        ),
        content: Text(
          Platform.isAndroid
              ? 'Connect Aarogya to Health Connect so daily steps count toward your calories burned. You can also turn this on later in Settings.'
              : 'Connect Aarogya to Apple Health so daily steps count toward your calories burned. You can also turn this on later in Settings.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Connect')),
        ],
      ),
    );
    if (ok == true && mounted) {
      final granted = await s.connectHealth();
      if (mounted && !granted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Could not open Health Connect yet. Check Settings or enter steps manually.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final sysBottom = MediaQuery.of(context).padding.bottom;
    final navClearance = (sysBottom > 0 ? sysBottom + 4 : 12.0) + 64.0 + 8.0;
    const navItems = [
      _NavSpec('Today', Icons.grid_view_outlined, Icons.grid_view_rounded),
      _NavSpec('Progress', Icons.show_chart_rounded, Icons.show_chart_rounded),
      _NavSpec('Promises', Icons.volunteer_activism_outlined, Icons.volunteer_activism_rounded),
      _NavSpec('Settings', Icons.tune_outlined, Icons.tune_rounded),
    ];

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: AarogyaBackdrop(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: const [
                    DashboardScreen(),
                    ProgressScreen(),
                    PromisesScreen(),
                    SettingsScreen(),
                  ],
                ),
              ),
              if (_tab == 0)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: bottomInset > 0 ? bottomInset : navClearance,
                  ),
                  child: const MessageBar(compactExpandable: true),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: bottomInset > 0
          ? null
          : _GlassBottomBar(
              items: navItems,
              selected: _tab,
              onSelect: (i) => setState(() => _tab = i),
            ),
    );
  }
}

class _NavSpec {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  const _NavSpec(this.label, this.icon, this.activeIcon);
}

class _GlassBottomBar extends StatelessWidget {
  final List<_NavSpec> items;
  final int selected;
  final ValueChanged<int> onSelect;

  const _GlassBottomBar({
    required this.items,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Mq.isDark(context);
    final sysBottom = MediaQuery.of(context).padding.bottom;
    final activePillBg = dark ? const Color(0xFFFFFFFF) : const Color(0xFF0A0A0C);
    final activePillFg = dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    final inactiveFg = dark ? const Color(0xFF9E9EA9) : const Color(0xFF5A5A64);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, sysBottom > 0 ? 4 : 12),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: dark ? Colors.black.withAlpha(155) : Colors.black.withAlpha(24),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
              if (dark)
                BoxShadow(
                  color: Colors.white.withAlpha(12),
                  blurRadius: 14,
                  offset: const Offset(0, -1),
                ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? [
                            Colors.white.withAlpha(32),
                            Colors.white.withAlpha(14),
                          ]
                        : [
                            Colors.white.withAlpha(205),
                            Colors.white.withAlpha(145),
                          ],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: dark
                        ? Colors.white.withAlpha(52)
                        : Colors.black.withAlpha(22),
                    width: 1.1,
                  ),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelect(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            height: double.infinity,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(23),
                              color: selected == i ? activePillBg : Colors.transparent,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  selected == i ? items[i].activeIcon : items[i].icon,
                                  size: 20,
                                  color: selected == i ? activePillFg : inactiveFg,
                                ),
                                const SizedBox(height: 2),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      items[i].label,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        letterSpacing: -0.1,
                                        fontWeight:
                                            selected == i ? FontWeight.w800 : FontWeight.w600,
                                        color: selected == i ? activePillFg : inactiveFg,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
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
}
