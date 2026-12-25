import '../config/food_modifiers_config.dart';
import '../models/food_item.dart';

/// User-selected modifiers for a single food item (applied per ONE serving).
class FoodModifiers {
  /// Chosen total sugar in tsp for one serving. `null` = standard (no change).
  /// When the food's `added_sugar_g` is unknown (null), this represents
  /// extra added sugar tsp (>= 0).
  final double? sugarTsp;

  /// Ghee/butter added on top in tsp (per one serving).
  final double gheeTsp;

  /// Oil level: 'less' | 'normal' | 'extra'.
  final String oilLevel;

  /// Salt level: 'less' | 'normal' | 'extra'.
  final String saltLevel;

  /// Portion preset multiplier: 0.75 (small) | 1.0 (regular) | 1.5 (large).
  final double portionScale;

  /// Custom grams for one serving; overrides [portionScale] when set.
  final double? customGrams;

  /// Where eaten: 'home' | 'canteen' | 'restaurant'. Only applied when
  /// `food.askHomeOrOutside` is true.
  final String whereEaten;

  const FoodModifiers({
    this.sugarTsp,
    this.gheeTsp = 0.0,
    this.oilLevel = 'normal',
    this.saltLevel = 'normal',
    this.portionScale = 1.0,
    this.customGrams,
    this.whereEaten = 'home',
  });

  bool get isDefault =>
      sugarTsp == null &&
      gheeTsp == 0.0 &&
      oilLevel == 'normal' &&
      saltLevel == 'normal' &&
      portionScale == 1.0 &&
      customGrams == null &&
      whereEaten == 'home';

  FoodModifiers copyWith({
    double? Function()? sugarTsp,
    double? gheeTsp,
    String? oilLevel,
    String? saltLevel,
    double? portionScale,
    double? Function()? customGrams,
    String? whereEaten,
  }) =>
      FoodModifiers(
        sugarTsp: sugarTsp != null ? sugarTsp() : this.sugarTsp,
        gheeTsp: gheeTsp ?? this.gheeTsp,
        oilLevel: oilLevel ?? this.oilLevel,
        saltLevel: saltLevel ?? this.saltLevel,
        portionScale: portionScale ?? this.portionScale,
        customGrams: customGrams != null ? customGrams() : this.customGrams,
        whereEaten: whereEaten ?? this.whereEaten,
      );

  /// Canonical signature used to detect 2 identical choices for auto-defaults.
  String signature() =>
      's:${sugarTsp?.toStringAsFixed(2) ?? 'std'}|'
      'g:${gheeTsp.toStringAsFixed(2)}|'
      'o:$oilLevel|'
      'na:$saltLevel|'
      'p:${portionScale.toStringAsFixed(2)}|'
      'cg:${customGrams?.toStringAsFixed(1) ?? 'none'}|'
      'w:$whereEaten';

  String describe({FoodItem? food}) {
    final parts = <String>[];
    if (customGrams != null) {
      parts.add('${customGrams!.round()} g');
    } else if (portionScale != 1.0) {
      parts.add(portionScale < 1.0 ? 'small' : 'large');
    }
    if (sugarTsp != null) {
      final t = sugarTsp!;
      if (t == 0) {
        parts.add('no sugar');
      } else {
        final fmt = t == t.roundToDouble() ? '${t.round()}' : t.toStringAsFixed(1);
        parts.add(food != null && !food.hasAddedSugarData ? '+$fmt tsp sugar' : '$fmt tsp sugar');
      }
    }
    if (gheeTsp > 0) {
      final fmt = gheeTsp == gheeTsp.roundToDouble()
          ? '${gheeTsp.round()}'
          : gheeTsp.toStringAsFixed(1);
      parts.add('$fmt tsp ghee');
    }
    if (oilLevel != 'normal') parts.add('$oilLevel oil');
    if (saltLevel != 'normal') parts.add('$saltLevel salt');
    if (whereEaten != 'home') parts.add(whereEaten);
    return parts.join(', ');
  }

  Map<String, dynamic> toJson() => {
        if (sugarTsp != null) 'sugarTsp': sugarTsp,
        if (gheeTsp != 0.0) 'gheeTsp': gheeTsp,
        if (oilLevel != 'normal') 'oilLevel': oilLevel,
        if (saltLevel != 'normal') 'saltLevel': saltLevel,
        if (portionScale != 1.0) 'portionScale': portionScale,
        if (customGrams != null) 'customGrams': customGrams,
        if (whereEaten != 'home') 'whereEaten': whereEaten,
      };

  factory FoodModifiers.fromJson(Map<String, dynamic> j) => FoodModifiers(
        sugarTsp: (j['sugarTsp'] as num?)?.toDouble(),
        gheeTsp: ((j['gheeTsp'] ?? 0) as num).toDouble(),
        oilLevel: (j['oilLevel'] ?? 'normal') as String,
        saltLevel: (j['saltLevel'] ?? 'normal') as String,
        portionScale: ((j['portionScale'] ?? 1.0) as num).toDouble(),
        customGrams: (j['customGrams'] as num?)?.toDouble(),
        whereEaten: (j['whereEaten'] ?? 'home') as String,
      );
}

/// Final computed nutrition snapshot for a logged food + servings + modifiers.
/// Blank/unknown nutrients stay `null` (never zero).
class ModifiedNutrition {
  final double kcal;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? satFat;
  final double? totalSugar;
  final double? addedSugar;
  final double? naturalSugar;
  final double? fiber;
  final double? sodium;
  final double? cholesterol;
  final double? iron;
  final double? zinc;
  final Map<String, double?> nutrients;

  const ModifiedNutrition({
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.satFat,
    required this.totalSugar,
    required this.addedSugar,
    required this.naturalSugar,
    required this.fiber,
    required this.sodium,
    required this.cholesterol,
    required this.iron,
    required this.zinc,
    required this.nutrients,
  });

  static String formatValue(double? value, String unit, {int decimals = 1}) {
    if (value == null) return 'not available';
    final s = decimals == 0
        ? '${value.round()}'
        : (value == value.roundToDouble()
            ? '${value.round()}'
            : value.toStringAsFixed(decimals));
    return unit.isEmpty ? s : '$s $unit';
  }
}

/// Plain-Dart calculator for:
///   final = (per100g * serving_g / 100 + modifier_changes) * number_of_servings
/// Modifier changes are per ONE serving. No value may go below zero.
class FoodModifierCalc {
  const FoodModifierCalc._();

  static const List<String> _allKeys = [
    'kcal',
    'protein_g',
    'carb_g',
    'fat_g',
    'total_sugar_g',
    'added_sugar_g',
    'natural_sugar_g',
    'sat_fat_g',
    'mufa_g',
    'pufa_g',
    'fibre_g',
    'cholesterol_mg',
    'sodium_mg',
    'potassium_mg',
    'calcium_mg',
    'iron_mg',
    'zinc_mg',
    'magnesium_mg',
    'vit_a_ug',
    'vit_c_mg',
    'vit_d2_ug',
    'vit_d3_ug',
    'vit_e_mg',
    'vit_k1_ug',
    'folate_ug',
    'b1_mg',
    'b2_mg',
    'b3_mg',
    'b6_mg',
  ];

  static ModifiedNutrition calculate({
    required FoodItem food,
    required double servings,
    FoodModifiers modifiers = const FoodModifiers(),
    FoodItem? gheeRow,
  }) {
    final servingG = food.servingG ?? food.gramsPerUnit ?? 100.0;
    final portionMult = (modifiers.customGrams != null && servingG > 0)
        ? (modifiers.customGrams! / servingG)
        : modifiers.portionScale;

    // 1. Base per-1-serving values scaled by portion.
    final work = <String, double?>{};
    for (final k in _allKeys) {
      final base = food.perServingOrNull(k);
      work[k] = base == null ? null : base * portionMult;
    }

    void addDelta(String key, double delta) {
      final cur = work[key];
      if (cur == null) return; // Unknown stays null, never invented from 0.
      work[key] = cur + delta;
    }

    // 2. Sugar modifier (1 tsp = 4 g = 16 kcal).
    if (modifiers.sugarTsp != null) {
      final chosenG = modifiers.sugarTsp! * FoodModifiersConfig.sugarGramsPerTsp;
      if (food.hasAddedSugarData) {
        final stdG = food.addedSugarPerServing!;
        final deltaG = chosenG - stdG;
        addDelta('kcal', deltaG * FoodModifiersConfig.sugarKcalPerGram);
        addDelta('carb_g', deltaG);
        addDelta('added_sugar_g', deltaG);
        addDelta('total_sugar_g', deltaG);
      } else if (chosenG > 0) {
        // Added sugar base is unknown; only allow adding sugar.
        addDelta('kcal', chosenG * FoodModifiersConfig.sugarKcalPerGram);
        addDelta('carb_g', chosenG);
        addDelta('total_sugar_g', chosenG);
      }
    }

    // 3. Ghee / butter on top (1 tsp = 4 g fat, 36 kcal; use ghee row if available).
    if (modifiers.gheeTsp > 0) {
      final gheeG = modifiers.gheeTsp * FoodModifiersConfig.gheeGramsPerTsp;
      if (gheeRow != null && gheeRow.per100g != null) {
        for (final k in _allKeys) {
          final gPer100 = gheeRow.per100g![k];
          if (gPer100 != null) {
            addDelta(k, gPer100 * gheeG / 100.0);
          }
        }
      } else {
        addDelta('kcal', modifiers.gheeTsp * FoodModifiersConfig.gheeKcalPerTsp);
        addDelta('fat_g', modifiers.gheeTsp * FoodModifiersConfig.gheeFatGramsPerTsp);
        addDelta('sat_fat_g', FoodModifiersConfig.gheeFallbackSatFatPer100g * gheeG / 100.0);
        addDelta('mufa_g', FoodModifiersConfig.gheeFallbackMufaPer100g * gheeG / 100.0);
        addDelta('pufa_g', FoodModifiersConfig.gheeFallbackPufaPer100g * gheeG / 100.0);
      }
    }

    // 4. Oil level (sabzi, dal, curry): less -1 tsp, normal 0, extra +1 tsp.
    if (modifiers.oilLevel == 'less') {
      addDelta('kcal', -FoodModifiersConfig.oilKcalPerTsp);
      addDelta('fat_g', -FoodModifiersConfig.oilGramsPerTsp);
    } else if (modifiers.oilLevel == 'extra') {
      addDelta('kcal', FoodModifiersConfig.oilKcalPerTsp);
      addDelta('fat_g', FoodModifiersConfig.oilGramsPerTsp);
    }

    // 5. Salt level: less -580 mg, normal 0, extra +580 mg sodium.
    if (modifiers.saltLevel == 'less') {
      addDelta('sodium_mg', -FoodModifiersConfig.saltSodiumDeltaMg);
    } else if (modifiers.saltLevel == 'extra') {
      addDelta('sodium_mg', FoodModifiersConfig.saltSodiumDeltaMg);
    }

    // 6. Where eaten (only if ask_home_or_outside == Yes).
    if (food.askHomeOrOutside && modifiers.whereEaten != 'home') {
      final isRich = FoodModifiersConfig.isRichOutsideCategory(food.group, food.name);
      final double extraFatG;
      if (modifiers.whereEaten == 'canteen') {
        extraFatG = isRich
            ? FoodModifiersConfig.outsideCanteenRichFatG
            : FoodModifiersConfig.outsideCanteenLightFatG;
      } else if (modifiers.whereEaten == 'restaurant') {
        extraFatG = isRich
            ? FoodModifiersConfig.outsideRestaurantRichFatG
            : FoodModifiersConfig.outsideRestaurantLightFatG;
      } else {
        extraFatG = 0.0;
      }
      if (extraFatG > 0) {
        addDelta('fat_g', extraFatG);
        addDelta('kcal', extraFatG * FoodModifiersConfig.fatKcalPerGram);
      }
    }

    // 7. Clamp >= 0 and multiply by number_of_servings.
    final out = <String, double?>{};
    final safeServings = servings < 0 ? 0.0 : servings;
    for (final k in _allKeys) {
      final v = work[k];
      out[k] = v == null ? null : (v < 0 ? 0.0 : v) * safeServings;
    }

    return ModifiedNutrition(
      kcal: out['kcal'] ?? 0.0,
      protein: out['protein_g'],
      carbs: out['carb_g'],
      fat: out['fat_g'],
      satFat: out['sat_fat_g'],
      totalSugar: out['total_sugar_g'],
      addedSugar: out['added_sugar_g'],
      naturalSugar: out['natural_sugar_g'],
      fiber: out['fibre_g'],
      sodium: out['sodium_mg'],
      cholesterol: out['cholesterol_mg'],
      iron: out['iron_mg'],
      zinc: out['zinc_mg'],
      nutrients: out,
    );
  }
}
