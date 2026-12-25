import '../core/text_utils.dart';
import '../models/food_item.dart';
import 'food_modifier_calc.dart';
import 'food_modifier_parser.dart';

class FoodMatch {
  final FoodItem food;
  final double score; // 0..1
  const FoodMatch(this.food, this.score);
}

class _RankedMatch {
  final FoodItem food;
  final double score;
  final double rank;
  const _RankedMatch(this.food, this.score, this.rank);
}

/// One item typed by the user, e.g. "2 roti" -> qty 2, query "roti".
class ParsedItem {
  final double qty;
  final double? grams; // "150 g paneer" -> grams 150
  final String query;
  final String raw;
  final FoodModifiers? modifiers;
  final bool mentionedSpicy;
  const ParsedItem({
    required this.qty,
    this.grams,
    required this.query,
    required this.raw,
    this.modifiers,
    this.mentionedSpicy = false,
  });
}

class FoodSearch {
  final List<FoodItem> foods;
  final Map<String, int> frequency;
  const FoodSearch(this.foods, {this.frequency = const {}});

  static const Set<String> _stapleCats = {
    'dairy',
    'roti_bread',
    'dal_curry',
    'rice_grain',
    'sabji',
    'fruit',
    'vegetable',
  };

  static const Set<String> _sweetJunkIntentWords = {
    'cake',
    'cookie',
    'cookies',
    'biscuit',
    'biscuits',
    'chocolate',
    'cadbury',
    'sweet',
    'sweets',
    'halwa',
    'barfi',
    'laddu',
    'ladoo',
    'jalebi',
    'gulab',
    'jamun',
    'chips',
    'kurkure',
    'namkeen',
    'bhujia',
    'maggi',
    'noodle',
    'noodles',
    'pasta',
    'burger',
    'pizza',
    'candy',
    'ice',
    'cream',
    'shake',
    'milkshake',
    'soda',
    'cola',
  };

  static final RegExp _headwordSep = RegExp(r'[,(\[/]');
  static final RegExp _nonAlnum = RegExp(r'[^a-z0-9]+');

  static String _headword(String phrase) {
    final cut = phrase.split(_headwordSep).first.trim();
    return cut.isEmpty ? phrase : cut;
  }

  static String _normKey(String s) =>
      s.toLowerCase().replaceAll(_nonAlnum, ' ').trim();

  /// Multi-signal search over names and aliases:
  /// Exact > Headword > StartsWith > Contains, with staple priors,
  /// unrequested sweet/junk penalty, personal frequency boost, and dedup.
  List<FoodMatch> search(String query, {int limit = 8, String? sourceType, bool preferPrepared = true}) {
    final q = tokens(query);
    if (q.isEmpty) return [];
    final qNorm = _normKey(query);
    final wantsSweetOrJunk = q.any(_sweetJunkIntentWords.contains);

    final scored = <_RankedMatch>[];
    for (final f in foods) {
      if (sourceType != null && f.sourceType != sourceType) continue;

      var bestText = 0.0;
      var bestRank = -999.0;

      for (var pi = 0; pi < f.phrases.length; pi++) {
        final phrase = f.phrases[pi];
        final isPrimaryName = pi == 0;
        final p = tokens(phrase);
        if (p.isEmpty) continue;
        final textScore = _score(q, p);
        if (textScore < 0.35) continue;

        final pNorm = _normKey(phrase);
        final headNorm = _normKey(_headword(phrase));
        final headToks = tokens(_headword(phrase));

        // 1. Exact & Headword tier (0..45) + Primary Name bonus (+15)
        double tier = 0;
        if (pNorm == qNorm) {
          tier = 45;
        } else if (headNorm == qNorm ||
            (q.length == 1 && headToks.length == 1 && fuzzyWordEq(q.first, headToks.first))) {
          tier = 38;
        } else if (pNorm.startsWith('$qNorm ') || pNorm.startsWith(qNorm)) {
          tier = 22;
        } else if (headToks.any((t) => q.every((qt) => fuzzyWordEq(qt, t) || t.startsWith(qt)))) {
          tier = 16;
        } else {
          tier = 10;
        }
        if (isPrimaryName) tier += 15;

        // 2. Token coverage & conciseness (0..25)
        final cov = textScore * 25.0;

        // 3. Category & Staple prior (0..12)
        double prior = 0;
        if (_stapleCats.contains(f.category)) prior += 8;
        if (preferPrepared) {
          if (f.sourceType == 'cooked') {
            prior += 4;
          } else if (f.sourceType == 'raw' && (headNorm == qNorm || tier >= 38)) {
            // Do not penalize raw single-ingredient staples (e.g. Milk, Egg, Apple, Paneer).
            prior += 4;
          } else if (f.sourceType == 'raw') {
            prior -= 4;
          }
        }

        // 4. Personal history & custom food boost (0..15)
        double personal = f.custom ? 8.0 : 0.0;
        final freq = frequency[f.id] ?? 0;
        if (freq > 0) personal += (freq * 3.0).clamp(0.0, 12.0);

        // 5. Unrequested sweet/junk penalty (-12), but never penalize plain dairy staples
        double penalty = 0;
        final isPlainDairy = f.category == 'dairy' && f.sourceType == 'raw';
        if (!wantsSweetOrJunk &&
            !isPlainDairy &&
            (f.tags.contains('sweet') || f.tags.contains('junk') || f.tags.contains('sugary_drink'))) {
          penalty = 12.0;
        }

        final rank = tier + cov + prior + personal - penalty;
        if (rank > bestRank) {
          bestRank = rank;
          // Keep FoodMatch.score calibrated in 0..1 for fast-path callers.
          final boostedText = (tier >= 38 && textScore >= 0.55)
              ? (textScore + 0.30).clamp(0.0, 0.99)
              : textScore;
          bestText = boostedText;
        }
      }

      if (bestRank > -900) {
        scored.add(_RankedMatch(f, bestText, bestRank));
      }
    }

    scored.sort((a, b) {
      final c = b.rank.compareTo(a.rank);
      if (c != 0) return c;
      return a.food.name.length.compareTo(b.food.name.length);
    });

    // Deduplicate case-insensitive / punctuation-identical names in results.
    final out = <FoodMatch>[];
    final seenNames = <String>{};
    for (final m in scored) {
      final key = _normKey(m.food.name);
      if (seenNames.add(key)) {
        out.add(FoodMatch(m.food, m.score));
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  /// Foods whose name/alias appears inside [text] (most specific first).
  /// Used to understand "I'm craving hot chocolate" without extracting words.
  List<FoodItem> findMentioned(String text) {
    final scored = <MapEntry<FoodItem, int>>[];
    for (final f in foods) {
      var best = 0;
      for (final phrase in f.phrases) {
        final n = tokens(phrase).length;
        if (n > best && containsPhraseFuzzy(text, phrase)) best = n;
      }
      if (best > 0) scored.add(MapEntry(f, best));
    }
    scored.sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.name.length.compareTo(b.key.name.length);
    });
    return scored.map((e) => e.key).toList();
  }

  static double _score(List<String> q, List<String> p) {
    if (p.isEmpty) return 0;
    if (q.length == p.length) {
      var same = true;
      for (var i = 0; i < q.length; i++) {
        if (q[i] != p[i]) {
          same = false;
          break;
        }
      }
      if (same) return 1.0;
    }
    var inP = 0;
    for (final t in q) {
      if (p.any((x) => fuzzyWordEq(t, x) || (t.length >= 3 && x.startsWith(t)))) inP++;
    }
    if (inP == 0) return 0;
    var inQ = 0;
    for (final t in p) {
      if (q.any((x) => fuzzyWordEq(t, x) || (x.length >= 3 && t.startsWith(x)))) inQ++;
    }
    final fq = inP / q.length;
    final fp = inQ / p.length;
    var s = 0.6 * fq + 0.4 * fp;
    if (fq == 1.0) s += 0.1;
    return s > 0.99 ? 0.99 : s;
  }

  // ---------------------------------------------------------------- parsing

  static final RegExp _sep = RegExp(
      r'\s*(?:,|;|\n|\+|&|\band\b|\bwith\b|\baur\b)\s*',
      caseSensitive: false);

  static const Map<String, double> _numWords = {
    'a': 1,
    'an': 1,
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'ten': 10,
    'half': 0.5,
    'quarter': 0.25,
    'ek': 1,
    'do': 2,
    'teen': 3,
  };

  static const Set<String> _unitWords = {
    'katori', 'katoris', 'bowl', 'bowls', 'cup', 'cups', 'plate', 'plates', 'piece',
    'pieces', 'pc', 'pcs', 'glass', 'glasses', 'slice', 'slices', 'spoon', 'spoons',
    'tsp', 'tbsp', 'handful', 'handfuls', 'serving', 'servings', 'scoop', 'scoops',
    'bottle', 'bottles', 'can', 'cans', 'packet', 'packets', 'g', 'gm', 'gms', 'gram',
    'grams',
  };

  static const Set<String> _gramWords = {'g', 'gm', 'gms', 'gram', 'grams'};

  static double? _toNumber(String tok) {
    if (tok.contains('/')) {
      final parts = tok.split('/');
      final a = double.tryParse(parts[0].trim());
      final b = double.tryParse(parts[1].trim());
      if (a != null && b != null && b != 0) return a / b;
      return null;
    }
    return double.tryParse(tok) ?? _numWords[tok];
  }

  /// "2 roti, 1 katori dal and rice" -> [2 roti, 1 dal, 1 rice]
  static List<ParsedItem> parseEntries(String input) {
    final out = <ParsedItem>[];
    for (final seg in input.split(_sep)) {
      var s = seg.trim().toLowerCase();
      if (s.isEmpty) continue;
      double? qty;
      double? grams;

      final m = RegExp(r'^(\d+\s*/\s*\d+|\d+(?:\.\d+)?|[a-z]+)\s*').firstMatch(s);
      if (m != null) {
        final v = _toNumber(m.group(1)!);
        if (v != null) {
          qty = v;
          s = s.substring(m.end);
        }
      }

      while (true) {
        final um = RegExp(r'^([a-z]+)\b\s*').firstMatch(s);
        if (um == null) break;
        final w = um.group(1)!;
        if (w == 'of') {
          s = s.substring(um.end);
          continue;
        }
        if (_unitWords.contains(w)) {
          if (_gramWords.contains(w) && qty != null) {
            grams = qty;
            qty = null;
          }
          s = s.substring(um.end);
          continue;
        }
        break;
      }

      if (qty == null && grams == null) {
        final tm = RegExp(r'^(.*?)\s+(?:x\s*)?(\d+(?:\.\d+)?)$').firstMatch(s);
        if (tm != null) {
          s = tm.group(1)!;
          qty = double.tryParse(tm.group(2)!);
        }
      }

      s = s.trim();
      if (s.isEmpty) continue;
      final modRes = FoodModifierParser.parse(s);
      out.add(ParsedItem(
        qty: qty ?? 1,
        grams: grams,
        query: modRes.cleanQuery,
        raw: seg.trim(),
        modifiers: modRes.modifiers.isDefault ? null : modRes.modifiers,
        mentionedSpicy: modRes.mentionedSpicy,
      ));
    }
    return out;
  }
}
