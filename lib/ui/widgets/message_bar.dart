import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../flows.dart';
import '../screens/log_food_sheet.dart';
import '../theme.dart';
import 'common.dart';

/// Monochrome frosted-glass composer bar with compact expandable mode on Home.
class MessageBar extends StatefulWidget {
  final bool showQuickPrompts;
  final bool compactExpandable;
  const MessageBar({
    super.key,
    this.showQuickPrompts = false,
    this.compactExpandable = false,
  });

  @override
  State<MessageBar> createState() => _MessageBarState();
}

class _MessageBarState extends State<MessageBar> {
  final _c = TextEditingController();
  final _focus = FocusNode();
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!mounted) return;
    if (!_focus.hasFocus && _c.text.trim().isEmpty && _expanded) {
      setState(() => _expanded = false);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _expandAndFocus() {
    setState(() => _expanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  Future<void> _send(AppState st, [String? override]) async {
    final text = (override ?? _c.text).trim();
    if (text.isEmpty || st.busy) return;
    if (override == null) {
      _c.clear();
      _focus.unfocus();
      _expanded = false;
    }
    final res = await st.processMessage(text);
    if (!mounted) return;
    if (res.unmatched.isNotEmpty) {
      await handleUnmatched(context, st, res.unmatched);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final dark = Mq.isDark(context);

    final isCompact =
        widget.compactExpandable && !_expanded && !_focus.hasFocus && _c.text.trim().isEmpty && !st.busy;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (st.pendingStage == 'kcal') _PendingPanel(st),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Align(
            alignment: Alignment.center,
            child: TapRegion(
              onTapOutside: (_) {
                if (!widget.compactExpandable) return;
                if (_focus.hasFocus) _focus.unfocus();
                if (_expanded && _c.text.trim().isEmpty) {
                  setState(() => _expanded = false);
                }
              },
              child: AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: RepaintBoundary(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: dark
                            ? [
                                Colors.white.withAlpha(26),
                                Colors.white.withAlpha(12),
                              ]
                            : [
                                Colors.white.withAlpha(235),
                                Colors.white.withAlpha(195),
                              ],
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: dark
                            ? Colors.white.withAlpha(46)
                            : Colors.black.withAlpha(20),
                        width: 1,
                      ),
                    ),
                    child: isCompact
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Search & log food',
                                style: IconButton.styleFrom(
                                  backgroundColor: cs.onSurface.withAlpha(dark ? 22 : 12),
                                ),
                                icon: Icon(Icons.add_rounded, color: cs.onSurface, size: 21),
                                onPressed: () => showLogFoodSheet(context),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: _expandAndFocus,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  child: Text(
                                    'AarogyaCharya',
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: Theme.of(context).hintColor,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Ask AarogyaCharya',
                                style: IconButton.styleFrom(
                                  backgroundColor: cs.primary,
                                  foregroundColor: cs.onPrimary,
                                ),
                                onPressed: _expandAndFocus,
                                icon: const Icon(Icons.arrow_forward_rounded, size: 19),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              IconButton(
                                tooltip: 'Search & log food',
                                style: IconButton.styleFrom(
                                  backgroundColor: cs.onSurface.withAlpha(dark ? 22 : 12),
                                ),
                                icon: Icon(Icons.add_rounded, color: cs.onSurface, size: 21),
                                onPressed: st.busy ? null : () => showLogFoodSheet(context),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _c,
                                  focusNode: _focus,
                                  minLines: 1,
                                  maxLines: 3,
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) => _send(st),
                                  style: const TextStyle(fontSize: 14.5),
                                  decoration: InputDecoration(
                                    hintText: 'Log food or ask AarogyaCharya...',
                                    hintMaxLines: 1,
                                    hintStyle: TextStyle(
                                      color: Theme.of(context).hintColor,
                                      fontSize: 13.5,
                                    ),
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 10),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Send',
                                style: IconButton.styleFrom(
                                  backgroundColor:
                                      st.busy ? cs.surfaceContainerHighest : cs.primary,
                                  foregroundColor: cs.onPrimary,
                                ),
                                onPressed: st.busy ? null : () => _send(st),
                                icon: st.busy
                                    ? const SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.arrow_forward_rounded, size: 19),
                              ),
                            ],
                          ),
                  ),
                ),
                ),
              ),
            ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shown when the user picked "I'll type it" or AI estimates calories for a new food.
class _PendingPanel extends StatefulWidget {
  final AppState st;
  const _PendingPanel(this.st);

  @override
  State<_PendingPanel> createState() => _PendingPanelState();
}

class _PendingPanelState extends State<_PendingPanel> {
  final _kcal = TextEditingController();
  final _prot = TextEditingController();

  @override
  void dispose() {
    _kcal.dispose();
    _prot.dispose();
    super.dispose();
  }

  void _submit() {
    final k = double.tryParse(_kcal.text.trim());
    if (k == null || k <= 0 || k > 5000) return;
    final pr = double.tryParse(_prot.text.trim()) ?? 0;
    widget.st.fillPending(k, pr);
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    final accent = Mq.accent(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Panel(
        borderColor: accent.withAlpha(110),
        padding: const EdgeInsets.all(14),
        radius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AarogyaAiMark(size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Calories for: ${st.pendingFoodName}',
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: () => st.processMessage('skip'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Skip'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _kcal,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'kcal', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _prot,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Protein g (opt)', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _submit, child: const Text('Add')),
              ],
            ),
            if (st.canEstimate) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => st.processMessage('guess'),
                icon: const Icon(Icons.auto_fix_high, size: 16),
                label: const Text('Let AarogyaCharya estimate for me'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
