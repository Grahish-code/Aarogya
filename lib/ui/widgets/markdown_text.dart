import 'package:flutter/material.dart';

import '../theme.dart';

/// A small Markdown renderer for chat messages: headings, bullet and numbered
/// lists, **bold**, *italic* and `code`.
class MarkdownText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final bool selectable;
  const MarkdownText(this.text, {super.key, this.style, this.selectable = false});

  static final _bullet = RegExp(r'^\s*[-*•]\s+(.*)$');
  static final _numbered = RegExp(r'^\s*(\d+)[.)]\s+(.*)$');
  static final _heading = RegExp(r'^\s*(#{1,4})\s+(.*)$');
  static final _inline = RegExp(r'(\*\*[^*\n]+?\*\*|__[^_\n]+?__|`[^`\n]+?`|\*[^*\s][^*\n]*?\*)');

  List<InlineSpan> _spans(String s, TextStyle base, ColorScheme cs) {
    final out = <InlineSpan>[];
    var i = 0;
    for (final m in _inline.allMatches(s)) {
      if (m.start > i) out.add(TextSpan(text: s.substring(i, m.start)));
      final t = m.group(0)!;
      if (t.startsWith('**') || t.startsWith('__')) {
        out.add(TextSpan(
            text: t.substring(2, t.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w800)));
      } else if (t.startsWith('`')) {
        out.add(TextSpan(
            text: ' ${t.substring(1, t.length - 1)} ',
            style: TextStyle(
                fontFamily: 'monospace',
                fontSize: (base.fontSize ?? 14) - 1,
                backgroundColor: cs.primary.withAlpha(32))));
      } else {
        out.add(TextSpan(
            text: t.substring(1, t.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      i = m.end;
    }
    if (i < s.length) out.add(TextSpan(text: s.substring(i)));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final base = (style ?? Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
        .copyWith(height: 1.42);
    final rows = <Widget>[];

    Widget rich(String s, {TextStyle? extra}) {
      final st = extra == null ? base : base.merge(extra);
      final span = TextSpan(style: st, children: _spans(s, st, cs));
      return selectable ? SelectableText.rich(span) : Text.rich(span);
    }

    for (final raw in text.replaceAll('\r', '').split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        rows.add(const SizedBox(height: 6));
        continue;
      }
      final h = _heading.firstMatch(line);
      if (h != null) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: rich(h.group(2)!,
              extra: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: (base.fontSize ?? 14) + (h.group(1)!.length == 1 ? 3 : 1.5))),
        ));
        continue;
      }
      final b = _bullet.firstMatch(line);
      if (b != null) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 3, bottom: 3, left: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.only(top: 7.5, right: 9),
              decoration: BoxDecoration(
                color: Mq.accent(context),
                shape: BoxShape.circle,
              ),
            ),
            Expanded(child: rich(b.group(1)!)),
          ]),
        ));
        continue;
      }
      final n = _numbered.firstMatch(line);
      if (n != null) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 3, bottom: 3, left: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 24,
              child: Text('${n.group(1)}.',
                  style: base.copyWith(fontWeight: FontWeight.w800, color: cs.primary)),
            ),
            Expanded(child: rich(n.group(2)!)),
          ]),
        ));
        continue;
      }
      rows.add(Padding(padding: const EdgeInsets.symmetric(vertical: 1.5), child: rich(line)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }
}
