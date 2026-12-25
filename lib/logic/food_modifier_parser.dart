import '../config/food_modifiers_config.dart';
import 'food_modifier_calc.dart';

class LocalModifierParseResult {
  final String cleanQuery;
  final FoodModifiers modifiers;
  final bool mentionedSpicy;

  const LocalModifierParseResult({
    required this.cleanQuery,
    required this.modifiers,
    this.mentionedSpicy = false,
  });
}

/// Parses food modifier phrases locally before any AI call:
///   "no sugar", "bina cheeni", "kam tel", "extra ghee", "2 roti", etc.
/// "Spicy" alone changes nothing; [mentionedSpicy] lets the caller ask about oil.
class FoodModifierParser {
  const FoodModifierParser._();

  static final List<(RegExp, double)> _sugarRules = [
    (RegExp(r'\b(?:no|without|zero|bina|sugar[-\s]?free)\s+(?:sugar|cheeni|chini|shakkar)\b'), 0.0),
    (RegExp(r'\b(?:sugarless|unsweetened|feeka|fika)\b'), 0.0),
    (RegExp(r'\b(?:kam|less|little|low|thoda)\s+(?:sugar|cheeni|chini|meetha)\b'), 0.5),
    (RegExp(r'\b(\d+(?:\.\d+)?)\s*(?:tsp|teaspoon|spoon|chammach)\s+(?:of\s+)?(?:sugar|cheeni|chini)\b'), -1.0), // dynamic
    (RegExp(r'\b(?:extra|zyada|more|double)\s+(?:sugar|cheeni|chini|meetha)\b'), 2.0),
  ];

  static final List<(RegExp, double)> _gheeRules = [
    (RegExp(r'\b(?:no|without|bina)\s+(?:ghee|butter|makhan)\b'), 0.0),
    (RegExp(r'\b(\d+(?:\.\d+)?)\s*(?:tsp|teaspoon|spoon|chammach)\s+(?:of\s+)?(?:ghee|butter|makhan)\b'), -1.0), // dynamic
    (RegExp(r'\b(?:extra|zyada|more|heavy)\s+(?:ghee|butter|makhan)\b'), 2.0),
    (RegExp(r'\b(?:with|plus)\s+(?:ghee|butter|makhan)\b'), 1.0),
    (RegExp(r'\bghee\s+(?:on\s+top|wali|wala|roti)\b'), 1.0),
  ];

  static final List<(RegExp, String)> _oilRules = [
    (RegExp(r'\b(?:kam|less|low|little|minimal|light)\s+(?:oil|tel|ghee)\b'), 'less'),
    (RegExp(r'\b(?:extra|zyada|more|heavy|oily|deep\s+fried)\s*(?:oil|tel)?\b'), 'extra'),
  ];

  static final List<(RegExp, String)> _saltRules = [
    (RegExp(r'\b(?:kam|less|low|no|bina)\s+(?:salt|namak|sodium)\b'), 'less'),
    (RegExp(r'\b(?:extra|zyada|more|high|salty)\s+(?:salt|namak|sodium)\b'), 'extra'),
  ];

  static final List<(RegExp, double)> _portionRules = [
    (RegExp(r'\b(?:small|chota|chhoti|mini)\b'), FoodModifiersConfig.portionSmall),
    (RegExp(r'\b(?:large|big|bada|badi|jumbo|full)\b'), FoodModifiersConfig.portionLarge),
  ];

  static final List<(RegExp, String)> _whereRules = [
    (RegExp(r'\b(?:restaurant|hotel|dhaba|outside|bahar|bahar\s+ka|takeout|delivery|zomato|swiggy)\b'), 'restaurant'),
    (RegExp(r'\b(?:canteen|mess|hostel|office\s+cafeteria|cafeteria)\b'), 'canteen'),
    (RegExp(r'\b(?:home|homemade|ghar|ghar\s+ka)\b'), 'home'),
  ];

  static final RegExp _spicyRe = RegExp(r'\b(?:spicy|teekha|tikha|mirchi|masaledar)\b');

  static LocalModifierParseResult parse(String input) {
    var s = input.toLowerCase().trim();
    double? sugarTsp;
    double gheeTsp = 0.0;
    var oilLevel = 'normal';
    var saltLevel = 'normal';
    var portionScale = 1.0;
    var whereEaten = 'home';
    var mentionedSpicy = false;

    for (final rule in _sugarRules) {
      final m = rule.$1.firstMatch(s);
      if (m != null) {
        if (rule.$2 < 0 && m.groupCount >= 1) {
          sugarTsp = double.tryParse(m.group(1)!) ?? 1.0;
        } else {
          sugarTsp = rule.$2;
        }
        s = s.replaceFirst(rule.$1, ' ');
        break;
      }
    }

    for (final rule in _gheeRules) {
      final m = rule.$1.firstMatch(s);
      if (m != null) {
        if (rule.$2 < 0 && m.groupCount >= 1) {
          gheeTsp = double.tryParse(m.group(1)!) ?? 1.0;
        } else {
          gheeTsp = rule.$2;
        }
        s = s.replaceFirst(rule.$1, ' ');
        break;
      }
    }

    for (final rule in _oilRules) {
      if (rule.$1.hasMatch(s)) {
        oilLevel = rule.$2;
        s = s.replaceAll(rule.$1, ' ');
        break;
      }
    }

    for (final rule in _saltRules) {
      if (rule.$1.hasMatch(s)) {
        saltLevel = rule.$2;
        s = s.replaceAll(rule.$1, ' ');
        break;
      }
    }

    for (final rule in _portionRules) {
      if (rule.$1.hasMatch(s)) {
        portionScale = rule.$2;
        s = s.replaceAll(rule.$1, ' ');
        break;
      }
    }

    for (final rule in _whereRules) {
      if (rule.$1.hasMatch(s)) {
        whereEaten = rule.$2;
        s = s.replaceAll(rule.$1, ' ');
        break;
      }
    }

    if (_spicyRe.hasMatch(s)) {
      mentionedSpicy = true;
      s = s.replaceAll(_spicyRe, ' ');
    }

    // Clean leftover connector words like "with", "in", "without", "and".
    s = s
        .replaceAll(RegExp(r'\b(?:with|without|in|at|from)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return LocalModifierParseResult(
      cleanQuery: s.isEmpty ? input.trim() : s,
      modifiers: FoodModifiers(
        sugarTsp: sugarTsp,
        gheeTsp: gheeTsp,
        oilLevel: oilLevel,
        saltLevel: saltLevel,
        portionScale: portionScale,
        whereEaten: whereEaten,
      ),
      mentionedSpicy: mentionedSpicy,
    );
  }
}
