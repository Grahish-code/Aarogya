/// Lower-case, strip punctuation, keep letters/digits (incl. Devanagari).
String normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9ऀ-ॿ ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _singular(String t) {
  if (t.length > 3 && t.endsWith('s') && !t.endsWith('ss')) {
    return t.substring(0, t.length - 1);
  }
  return t;
}

List<String> tokens(String s) =>
    normalize(s).split(' ').where((t) => t.isNotEmpty).map(_singular).toList();

int levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      var best = prev[j] + 1;
      if (cur[j - 1] + 1 < best) best = cur[j - 1] + 1;
      if (prev[j - 1] + cost < best) best = prev[j - 1] + cost;
      cur[j] = best;
    }
    final tmp = prev;
    prev = cur;
    cur = tmp;
  }
  return prev[b.length];
}

/// "pizzzzaaa" -> "piza", "daal" -> "dal": runs of the same letter become one.
String skeleton(String w) => w.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);

/// Words match if equal, if they differ only by repeated letters, or (for longer
/// words) differ by a typo or two.
bool fuzzyWordEq(String a, String b) {
  if (a == b) return true;
  if (a.length >= 3 && b.length >= 3 && skeleton(a) == skeleton(b)) return true;
  final shorter = a.length < b.length ? a.length : b.length;
  if (shorter < 6) return false;
  final maxDist = shorter >= 9 ? 2 : 1;
  return levenshtein(a, b) <= maxDist;
}

/// True if the words of [phrase] appear consecutively (typo-tolerant) in [text].
bool containsPhraseFuzzy(String text, String phrase) {
  final t = tokens(text);
  final p = tokens(phrase);
  if (p.isEmpty || t.length < p.length) return false;
  for (var i = 0; i + p.length <= t.length; i++) {
    var ok = true;
    for (var j = 0; j < p.length; j++) {
      if (!fuzzyWordEq(t[i + j], p[j])) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

/// 2.0 -> "2", 1.5 -> "1.5", 0.25 -> "0.25"
String fmtNum(double v, [int decimals = 2]) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '');
    s = s.replaceAll(RegExp(r'\.$'), '');
  }
  return s;
}
