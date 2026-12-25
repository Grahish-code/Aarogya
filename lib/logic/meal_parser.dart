import 'food_search.dart';

class MealParse {
  final List<ParsedItem> items;
  final String? meal; // breakfast | lunch | snack | dinner
  final bool pastDay;
  const MealParse(this.items, this.meal, this.pastDay);
}

/// Turns a natural sentence into food items, quantities and a meal:
///   "I ate poha with dahi and a chai today in the breakfast"
///   -> poha x1, dahi x1, chai x1, meal = breakfast
///   "had half cup chai" -> chai x0.5
class MealParser {
  static final RegExp _verb = RegExp(
      r'\b(ate|eat|eats|eating|eaten|had|have|having|took|taking|drank|drink|drinking|consumed|finished|gulped|khaya|khaaya|khayi|piya)\b');
  static final RegExp _hindiEnd = RegExp(r'\b(khaya|khaaya|khayi|piya)\b');

  static final RegExp _mealWord =
      RegExp(r'\b(breakfast|brunch|lunch|dinner|supper|snacks?)\b');

  static final RegExp _past =
      RegExp(r'\b(yesterday|kal|last night|day before)\b');

  static final List<RegExp> _strip = [
    RegExp(r'\b(?:in|for|at|during|as)\s+(?:the\s+|my\s+)?(?:breakfast|brunch|lunch|dinner|supper|snacks?)\b'),
    RegExp(r'\b(?:breakfast|brunch|lunch|dinner|supper|snacks?)\b'),
    RegExp(r'\b(?:today|tonight|this\s+(?:morning|afternoon|evening|noon)|aaj|just\s+now|right\s+now|now|already|earlier|subah|shaam|raat)\b'),
    RegExp(r'\b(?:some|my|the|little|along|also|too|just|only|please|pls|then)\b'),
    RegExp(r'\b(?:a\s+bit\s+of|bit\s+of)\b'),
  ];

  static String _mealName(String w) {
    if (w == 'brunch') return 'breakfast';
    if (w == 'supper') return 'dinner';
    if (w.startsWith('snack')) return 'snack';
    return w;
  }

  static MealParse parse(String raw) {
    var t = raw.toLowerCase().replaceAll(RegExp(r"[’']"), '');
    t = t.replaceAll(RegExp(r'[.!]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

    final past = _past.hasMatch(t);
    final mm = _mealWord.firstMatch(t);
    final meal = mm == null ? null : _mealName(mm.group(1)!);

    // Take the part after the eating verb ("i ate X" -> X).
    // Hindi style puts the verb last ("maine poha khaya").
    var payload = t;
    final hv = _hindiEnd.firstMatch(t);
    if (hv != null) {
      payload = t.substring(0, hv.start).replaceFirst(RegExp(r'^maine\s+'), '');
    } else {
      final v = _verb.firstMatch(t);
      if (v != null) payload = t.substring(v.end);
    }

    // "breakfast: poha" style, where no verb is used.
    payload = payload.replaceFirst(RegExp(r'^\s*(?:for\s+)?(?:breakfast|brunch|lunch|dinner|supper|snacks?)\s*[:\-,]?\s*'), '');

    for (final r in _strip) {
      payload = payload.replaceAll(r, ' ');
    }
    payload = payload.replaceAll(RegExp(r'\s+'), ' ').trim();
    payload = payload.replaceAll(RegExp(r'^(?:and|with|,)\s+|\s+(?:and|with|,)$'), '').trim();

    final items = payload.isEmpty ? <ParsedItem>[] : FoodSearch.parseEntries(payload);
    return MealParse(items.where((i) => i.query.trim().length >= 2).toList(), meal, past);
  }
}
