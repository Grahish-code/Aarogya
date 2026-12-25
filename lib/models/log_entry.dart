import 'dart:math' as math;

/// One food inside a logged meal ("3 puri" inside "dinner").
class MealPart {
  final String name;
  final double qty;
  final String unit;
  final double kcal; // total for the quantity
  final double protein;
  final double carbs;
  final double fat;
  final double satFat;
  final double sugar;
  final double fiber;
  final double sodium;
  final double cholesterol;
  final double iron;
  final double zinc;
  final String quality; // good | ok | bad
  final String? foodId;
  final bool estimated;
  final double unc;
  final Map<String, dynamic>? modifiers;
  final Map<String, double?>? nutrientSnapshot;

  const MealPart({
    required this.name,
    required this.qty,
    required this.unit,
    required this.kcal,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.satFat = 0,
    this.sugar = 0,
    this.fiber = 0,
    this.sodium = 0,
    this.cholesterol = 0,
    this.iron = 0,
    this.zinc = 0,
    this.quality = 'ok',
    this.foodId,
    this.estimated = false,
    this.unc = 0.10,
    this.modifiers,
    this.nutrientSnapshot,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'qty': qty,
        'unit': unit,
        'kcal': kcal,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        if (satFat != 0) 'satFat': satFat,
        if (sugar != 0) 'sugar': sugar,
        if (fiber != 0) 'fiber': fiber,
        if (sodium != 0) 'sodium': sodium,
        if (cholesterol != 0) 'cholesterol': cholesterol,
        if (iron != 0) 'iron': iron,
        if (zinc != 0) 'zinc': zinc,
        'quality': quality,
        'foodId': foodId,
        'estimated': estimated,
        'unc': unc,
        if (modifiers != null && modifiers!.isNotEmpty) 'modifiers': modifiers,
        if (nutrientSnapshot != null) 'nutrientSnapshot': nutrientSnapshot,
      };

  factory MealPart.fromJson(Map<String, dynamic> j) => MealPart(
        name: j['name'] as String,
        qty: ((j['qty'] ?? 1) as num).toDouble(),
        unit: (j['unit'] ?? 'serving') as String,
        kcal: (j['kcal'] as num).toDouble(),
        protein: ((j['protein'] ?? 0) as num).toDouble(),
        carbs: ((j['carbs'] ?? 0) as num).toDouble(),
        fat: ((j['fat'] ?? 0) as num).toDouble(),
        satFat: ((j['satFat'] ?? 0) as num).toDouble(),
        sugar: ((j['sugar'] ?? 0) as num).toDouble(),
        fiber: ((j['fiber'] ?? 0) as num).toDouble(),
        sodium: ((j['sodium'] ?? 0) as num).toDouble(),
        cholesterol: ((j['cholesterol'] ?? 0) as num).toDouble(),
        iron: ((j['iron'] ?? 0) as num).toDouble(),
        zinc: ((j['zinc'] ?? 0) as num).toDouble(),
        quality: (j['quality'] ?? 'ok') as String,
        foodId: j['foodId'] as String?,
        estimated: (j['estimated'] ?? false) as bool,
        unc: ((j['unc'] ?? 0.15) as num).toDouble(),
        modifiers: j['modifiers'] is Map
            ? Map<String, dynamic>.from(j['modifiers'] as Map)
            : null,
        nutrientSnapshot: j['nutrientSnapshot'] is Map
            ? (j['nutrientSnapshot'] as Map).map(
                (k, v) => MapEntry(k.toString(), v == null ? null : (v as num).toDouble()),
              )
            : null,
      );

  MealPart copyWith({double? kcal, double? protein, String? foodId, bool? estimated, double? unc}) =>
      MealPart(
        name: name,
        qty: qty,
        unit: unit,
        kcal: kcal ?? this.kcal,
        protein: protein ?? this.protein,
        carbs: carbs,
        fat: fat,
        satFat: satFat,
        sugar: sugar,
        fiber: fiber,
        sodium: sodium,
        cholesterol: cholesterol,
        iron: iron,
        zinc: zinc,
        quality: quality,
        foodId: foodId ?? this.foodId,
        estimated: estimated ?? this.estimated,
        unc: unc ?? this.unc,
        modifiers: modifiers,
        nutrientSnapshot: nutrientSnapshot,
      );

  /// Scales this logged part proportionally to [newQty] servings while
  /// preserving null (unknown) values in [nutrientSnapshot].
  MealPart scaledToQty(double newQty) {
    if (newQty <= 0) return this;
    final factor = qty <= 0 ? newQty : (newQty / qty);
    final scaledSnapshot = nutrientSnapshot?.map(
      (k, v) => MapEntry(k, v == null ? null : v * factor),
    );
    return MealPart(
      name: name,
      qty: newQty,
      unit: unit,
      kcal: kcal * factor,
      protein: protein * factor,
      carbs: carbs * factor,
      fat: fat * factor,
      satFat: satFat * factor,
      sugar: sugar * factor,
      fiber: fiber * factor,
      sodium: sodium * factor,
      cholesterol: cholesterol * factor,
      iron: iron * factor,
      zinc: zinc * factor,
      quality: quality,
      foodId: foodId,
      estimated: estimated,
      unc: unc,
      modifiers: modifiers,
      nutrientSnapshot: scaledSnapshot,
    );
  }
}

/// One food the user ate. Nutrition values are the TOTAL for the logged quantity.
class LogEntry {
  final String id;
  final DateTime time;
  final String meal; // breakfast | lunch | snack | dinner
  final String name;
  final double qty;
  final String unit;
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;
  final double satFat;
  final double sugar;
  final double fiber;
  final double sodium;
  final double cholesterol;
  final double iron;
  final double zinc;
  final String? foodId;
  final String? promiseId; // set when this entry broke a promise
  final String quality; // good | ok | bad
  final bool estimated; // calories were estimated by the AI, not from the food list or the user
  final double unc; // uncertainty of the calories as a fraction (0.10 = plus or minus 10%)
  final List<MealPart> parts; // the foods inside this entry (a whole meal is ONE entry)

  const LogEntry({
    required this.id,
    required this.time,
    required this.meal,
    required this.name,
    required this.qty,
    required this.unit,
    required this.kcal,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.satFat = 0,
    this.sugar = 0,
    this.fiber = 0,
    this.sodium = 0,
    this.cholesterol = 0,
    this.iron = 0,
    this.zinc = 0,
    this.foodId,
    this.promiseId,
    this.quality = 'ok',
    this.estimated = false,
    this.unc = 0.10,
    this.parts = const [],
  });

  bool hasFood(String id) => foodId == id || parts.any((p) => p.foodId == id);

  /// One entry for a whole meal (or a single food) built from its parts.
  factory LogEntry.fromParts({
    required String id,
    required DateTime time,
    required String meal,
    required List<MealPart> parts,
    String? promiseId,
  }) {
    final kcal = parts.fold<double>(0, (a, p) => a + p.kcal);
    var v = 0.0;
    final byQ = <String, double>{};
    for (final p in parts) {
      v += (p.kcal * p.unc) * (p.kcal * p.unc);
      byQ[p.quality] = (byQ[p.quality] ?? 0) + p.kcal;
    }
    var q = 'ok';
    var best = -1.0;
    byQ.forEach((k, val) {
      if (val > best) {
        best = val;
        q = k;
      }
    });
    final single = parts.length == 1 ? parts.first : null;
    String name;
    if (single != null) {
      name = single.name;
    } else {
      final names = parts.map((p) => p.name.replaceAll(RegExp(r'\s*\(.*\)$'), '')).toList();
      name = names.length <= 4 ? names.join(', ') : '${names.take(3).join(', ')} +${names.length - 3} more';
    }
    return LogEntry(
      id: id,
      time: time,
      meal: meal,
      name: name,
      qty: single?.qty ?? 1,
      unit: single?.unit ?? 'meal',
      kcal: kcal,
      protein: parts.fold<double>(0, (a, p) => a + p.protein),
      carbs: parts.fold<double>(0, (a, p) => a + p.carbs),
      fat: parts.fold<double>(0, (a, p) => a + p.fat),
      satFat: parts.fold<double>(0, (a, p) => a + p.satFat),
      sugar: parts.fold<double>(0, (a, p) => a + p.sugar),
      fiber: parts.fold<double>(0, (a, p) => a + p.fiber),
      sodium: parts.fold<double>(0, (a, p) => a + p.sodium),
      cholesterol: parts.fold<double>(0, (a, p) => a + p.cholesterol),
      iron: parts.fold<double>(0, (a, p) => a + p.iron),
      zinc: parts.fold<double>(0, (a, p) => a + p.zinc),
      foodId: single?.foodId,
      promiseId: promiseId,
      quality: q,
      estimated: parts.any((p) => p.estimated),
      unc: kcal <= 0 ? 0.10 : (v <= 0 ? 0.10 : _sqrt(v) / kcal),
      parts: parts,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time.toIso8601String(),
        'meal': meal,
        'name': name,
        'qty': qty,
        'unit': unit,
        'kcal': kcal,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        if (satFat != 0) 'satFat': satFat,
        if (sugar != 0) 'sugar': sugar,
        if (fiber != 0) 'fiber': fiber,
        if (sodium != 0) 'sodium': sodium,
        if (cholesterol != 0) 'cholesterol': cholesterol,
        if (iron != 0) 'iron': iron,
        if (zinc != 0) 'zinc': zinc,
        'foodId': foodId,
        'promiseId': promiseId,
        'quality': quality,
        'estimated': estimated,
        'unc': unc,
        'parts': parts.map((e) => e.toJson()).toList(),
      };

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        id: j['id'] as String,
        time: DateTime.parse(j['time'] as String),
        meal: (j['meal'] ?? 'snack') as String,
        name: j['name'] as String,
        qty: (j['qty'] as num).toDouble(),
        unit: (j['unit'] ?? 'serving') as String,
        kcal: (j['kcal'] as num).toDouble(),
        protein: ((j['protein'] ?? 0) as num).toDouble(),
        carbs: ((j['carbs'] ?? 0) as num).toDouble(),
        fat: ((j['fat'] ?? 0) as num).toDouble(),
        satFat: ((j['satFat'] ?? 0) as num).toDouble(),
        sugar: ((j['sugar'] ?? 0) as num).toDouble(),
        fiber: ((j['fiber'] ?? 0) as num).toDouble(),
        sodium: ((j['sodium'] ?? 0) as num).toDouble(),
        cholesterol: ((j['cholesterol'] ?? 0) as num).toDouble(),
        iron: ((j['iron'] ?? 0) as num).toDouble(),
        zinc: ((j['zinc'] ?? 0) as num).toDouble(),
        foodId: j['foodId'] as String?,
        promiseId: j['promiseId'] as String?,
        quality: (j['quality'] ?? 'ok') as String,
        estimated: (j['estimated'] ?? false) as bool,
        unc: ((j['unc'] ?? 0.15) as num).toDouble(),
        parts: ((j['parts'] ?? const []) as List)
            .map((e) => MealPart.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

double _sqrt(double x) => x <= 0 ? 0 : math.sqrt(x);
