import '../core/text_utils.dart';

enum IntentType {
  craving,
  resisted,
  slipped,
  remember,
  customFood,
  weight,
  exercise,
  logFood,
  foodGuide,
  chat,
}

class ChatIntent {
  final IntentType type;
  final String payload;
  final double? number; // kcal, kg or minutes depending on type
  final double? qty;
  final String? meal;

  const ChatIntent(this.type, {this.payload = '', this.number, this.qty, this.meal});
}

/// Understands the common things you type in chat WITHOUT calling an AI.
/// Anything it does not recognise becomes [IntentType.chat].
class IntentParser {
  static const _cravingHints = [
    'crav',
    'tempt',
    'mann kar',
    'man kar',
    'mann hai',
    'man hai',
    'khane ka',
    'peene ka',
    'feel like',
    'feeling like',
    'want to eat',
    'wanna eat',
    'want to drink',
    'wanna drink',
    'urge',
  ];

  static const _resistedHints = [
    'i resisted',
    'resisted it',
    'resisted the',
    'i held',
    'held the line',
    'did not eat',
    'didn t eat',
    'i stayed strong',
    'avoided it',
    'skipped it',
    'i said no',
    'didn t have it',
    'did not have it',
  ];

  static const _slippedHints = [
    'i slipped',
    'i broke',
    'broke my promise',
    'broke the promise',
    'gave in',
    'i ate it',
    'i had it',
    'ate it anyway',
  ];

  static const _notFoodNames = ['goal', 'target', 'budget', 'limit', 'maintenance', 'tdee', 'bmr'];

  static String _meal(String raw) {
    final m = raw.toLowerCase();
    if (m.startsWith('snack')) return 'snack';
    if (m == 'brunch') return 'breakfast';
    return m;
  }

  static ChatIntent parse(String raw) {
    final text = raw.trim();
    final n = normalize(text);
    if (text.isEmpty) return const ChatIntent(IntentType.chat);

    // "remember: I get hungry after 10 pm"
    final rem = RegExp(
      r'^(?:please\s+)?(?:remember|note down|note|yaad rakh(?:na)?)(?:\s+that)?\s*[:\-]?\s+(.+)$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text);
    if (rem != null) return ChatIntent(IntentType.remember, payload: rem.group(1)!.trim());

    // "which foods are risky for me?" / "food guide"
    final asksGuide = RegExp(r'\b(which|what|tell me|list|show|give me|guide)\b').hasMatch(n) &&
        (RegExp(r'\b(risky|avoid|unhealthy|moderate|healthy|safe|bad)\b.*\b(foods?|dishes|items)\b').hasMatch(n) ||
            RegExp(r'\b(foods?|dishes)\b.*\b(risky|avoid|unhealthy|moderate|healthy|safe|bad)\b').hasMatch(n) ||
            n.contains('food guide'));
    if (asksGuide) return const ChatIntent(IntentType.foodGuide);

    if (_cravingHints.any((h) => n.contains(h))) {
      return ChatIntent(IntentType.craving, payload: text);
    }
    if (_resistedHints.any((h) => n.contains(h))) return const ChatIntent(IntentType.resisted);
    if (_slippedHints.any((h) => n.contains(h))) return const ChatIntent(IntentType.slipped);

    // "paneer roll = 450 kcal" / "2 x momos is 300 kcal"
    final cu = RegExp(
      r'^(?:log\s+|add\s+)?(?:(\d+(?:\.\d+)?)\s*(?:x|×)?\s*)?(.+?)\s*(?:=|:|-|is|has)\s*(\d{2,4})\s*(?:kcal|cals?|calories)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (cu != null) {
      final name = cu.group(2)!.trim();
      final nn = normalize(name);
      if (nn.isNotEmpty && !_notFoodNames.any((w) => nn.contains(w))) {
        return ChatIntent(
          IntentType.customFood,
          payload: name,
          number: double.parse(cu.group(3)!),
          qty: double.tryParse(cu.group(1) ?? '') ?? 1,
        );
      }
    }

    final w = RegExp(
      r'(?:weigh(?:t|ed|s)?|wazan)\s*(?:is|now|today|was|=|:)?\s*(\d{2,3}(?:\.\d+)?)\s*(?:kg|kgs|kilos?)?',
      caseSensitive: false,
    ).firstMatch(text);
    if (w != null) {
      final v = double.tryParse(w.group(1)!);
      if (v != null && v >= 25 && v <= 300) return ChatIntent(IntentType.weight, number: v);
    }

    final lower = text.toLowerCase();
    final act = RegExp(
      r'\b(walk(?:ed)?|ran|run(?:ning)?|jog(?:ged|ging)?|cycl(?:ed|ing)|swam|swim(?:ming)?|gym|workout|worked out|yoga|played|trained|training|hiit|football|cricket|badminton|danced?|zumba|hiked?|skipping|exercised?)\b',
    ).firstMatch(lower);
    final dur = RegExp(r'(\d+(?:\.\d+)?)\s*(hours?|hrs?|h|minutes?|mins?|m)\b').firstMatch(lower);
    if (act != null && dur != null) {
      var minutes = double.parse(dur.group(1)!);
      if (dur.group(2)!.startsWith('h')) minutes *= 60;
      return ChatIntent(IntentType.exercise, payload: text, number: minutes);
    }

    // Questions and "what if" talk are conversation, never a food log — UNLESS
    // the user explicitly asks the app to log/add food ("log 3 gulab jamun", "add this in my food log").
    final explicitLog = RegExp(
            r'^(?:(?:please|kindly|can\s+(?:u|you)\s+(?:please\s+)?)\s*)?(?:log|add)\b(?!(?:\s+(?:a\s+)?(?:promise|weight|step|steps|exercise|workout|goal|tracker)))|\b(?:log\s+(?:this|that|it|my)|(?:please|kindly)\s+(?:log|add)\b|add\s+(?:this|that|it)\s+(?:to|in)\s+(?:my\s+)?(?:food\s+)?log|in\s+my\s+(?:todays?|today.?s)\s+food)\b',
            caseSensitive: false)
        .hasMatch(text);
    final hypothetical = RegExp(
            r'\b(if|suppose|what happens?|what if|should i|can i|could i|would|whether|how much should|is it ok)\b')
        .hasMatch(n);
    if (explicitLog || (!text.contains('?') && !hypothetical)) {
      if (explicitLog) {
        final mealWord =
            RegExp(r'\b(breakfast|brunch|lunch|dinner|snacks?)\b', caseSensitive: false).firstMatch(text);
        return ChatIntent(
          IntentType.logFood,
          payload: text,
          meal: mealWord == null ? null : _meal(mealWord.group(1)!),
        );
      }

      final m1 = RegExp(
        r'^(?:for\s+)?(breakfast|brunch|lunch|dinner|snacks?)\b[\s,:\-]*(?:i\s+)?(?:ate|had|was|were)?\s*(.+)$',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(text);
      if (m1 != null && m1.group(2)!.trim().isNotEmpty) {
        return ChatIntent(IntentType.logFood, payload: m1.group(2)!.trim(), meal: _meal(m1.group(1)!));
      }

      final m2 = RegExp(
        r'\b(?:i\s+)?(?:just\s+|also\s+)?(?:ate|eaten|had|have\s+eaten|consumed|drink|drank|gulped|finished)\s+(.+)$',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(text);
      if (m2 != null) {
        final mealWord =
            RegExp(r'\b(breakfast|brunch|lunch|dinner|snacks?)\b', caseSensitive: false).firstMatch(text);
        return ChatIntent(
          IntentType.logFood,
          payload: m2.group(1)!.trim(),
          meal: mealWord == null ? null : _meal(mealWord.group(1)!),
        );
      }

      final hi = RegExp(
        r'^(?:maine\s+)?(.+?)\s+(?:khaya|khaaya|khayi|piya|pi liya|kha liya|khaa liya)$',
        caseSensitive: false,
      ).firstMatch(text);
      if (hi != null) return ChatIntent(IntentType.logFood, payload: hi.group(1)!.trim());
    }

    return const ChatIntent(IntentType.chat);
  }
}
