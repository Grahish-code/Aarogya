import 'dart:convert';

import '../core/text_utils.dart';

class SwapOption {
  final String name;
  final int kcal;
  final bool egg; // hidden from vegetarians
  const SwapOption(this.name, this.kcal, {this.egg = false});

  Map<String, dynamic> toJson() => {'name': name, 'kcal': kcal};
}

class SwapGroup {
  final String id;
  final List<String> keywords;
  final List<String> tags;
  final List<SwapOption> options;
  const SwapGroup(this.id, this.keywords, this.tags, this.options);
}

/// Picks healthier alternatives from assets/swaps.json. The calories come
/// from that file, never from an AI.
class SwapFinder {
  final List<SwapGroup> groups;
  const SwapFinder(this.groups);

  factory SwapFinder.fromJsonString(String source) {
    final list = jsonDecode(source) as List;
    return SwapFinder(list.map((e) {
      final m = e as Map<String, dynamic>;
      return SwapGroup(
        m['id'] as String,
        ((m['keywords'] ?? const []) as List).map((x) => x.toString()).toList(),
        ((m['tags'] ?? const []) as List).map((x) => x.toString()).toList(),
        ((m['options'] ?? const []) as List).map((x) {
          final o = x as Map<String, dynamic>;
          return SwapOption(o['name'] as String, (o['kcal'] as num).toInt(),
              egg: (o['egg'] ?? false) as bool);
        }).toList(),
      );
    }).toList());
  }

  List<SwapOption> find(String text,
      {Set<String> tags = const {}, bool vegetarian = false, int limit = 3}) {
    if (groups.isEmpty) return const [];
    SwapGroup? best;
    var bestScore = 0;
    SwapGroup? general;
    for (final g in groups) {
      if (g.id == 'general') {
        general = g;
        continue;
      }
      var score = 0;
      for (final k in g.keywords) {
        if (containsPhraseFuzzy(text, k)) score += 2 + tokens(k).length;
      }
      for (final t in g.tags) {
        if (tags.contains(t)) score += 1;
      }
      if (score > bestScore) {
        bestScore = score;
        best = g;
      }
    }
    final primary = best ?? general ?? groups.first;
    bool allowed(SwapOption o) => !(vegetarian && o.egg);
    final out = primary.options.where(allowed).toList();
    if (out.length < limit && general != null && general != primary) {
      for (final o in general.options) {
        if (allowed(o) && out.length < limit) out.add(o);
      }
    }
    return out.take(limit).toList();
  }
}
