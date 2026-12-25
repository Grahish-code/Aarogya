import '../core/dates.dart';

/// One row of the food database. All nutrition values are PER ONE [unit]
/// (for example per 1 roti, per 1 katori of dal).
class FoodItem {
  final String id;
  final String sourceType; // cooked | raw | packaged | custom
  final String category; // sabji | dal_curry | roti_bread | rice_grain | etc.
  final String name; // keep it short, no ingredients in brackets
  final List<String> aliases;
  final String unit; // "piece", "katori (150 g)", "cup" ...
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;
  final double satFat; // g
  final double sugar; // g
  final double fiber; // g
  final double sodium; // mg
  final double cholesterol; // mg
  final double iron; // mg
  final double zinc; // mg
  final List<String> tags; // sweet, fried, sugary_drink, alcohol, junk, ...
  final bool veg;
  final bool custom; // added by the user
  final double? gramsPerUnit; // set when the unit is a weight, e.g. 100 g
  // Aarogya Food Database v2 fields (per 100 g + serving metadata)
  final String group; // raw CSV group ("Beverage", "Sabzi & curry", etc.)
  final String diet; // Veg | Contains egg | Non-veg
  final String dairy; // Yes | No | Unknown
  final String confidence; // A | B | C | D | E
  final double? servingG; // grams in one serving
  final bool askHomeOrOutside; // true when ask_home_or_outside == Yes
  final String servingFlag;
  final Map<String, double?>? per100g; // null value = unknown (never 0)

  const FoodItem({
    required this.id,
    this.sourceType = 'cooked',
    this.category = '',
    required this.name,
    this.aliases = const [],
    this.unit = 'serving',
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
    this.tags = const [],
    this.veg = true,
    this.custom = false,
    this.gramsPerUnit,
    this.group = '',
    this.diet = 'Veg',
    this.dairy = 'Unknown',
    this.confidence = 'B',
    this.servingG,
    this.askHomeOrOutside = false,
    this.servingFlag = '',
    this.per100g,
  });

  /// Returns one serving's nutrient value, or `null` if unknown/blank in v2 DB.
  double? perServingOrNull(String key) {
    if (per100g != null) {
      if (!per100g!.containsKey(key)) return null;
      final v = per100g![key];
      if (v == null) return null;
      final sg = servingG ?? gramsPerUnit ?? 100.0;
      return v * sg / 100.0;
    }
    switch (key) {
      case 'kcal':
        return kcal;
      case 'protein_g':
        return protein;
      case 'carb_g':
        return carbs;
      case 'fat_g':
        return fat;
      case 'total_sugar_g':
        return sugar;
      case 'sat_fat_g':
        return satFat;
      case 'fibre_g':
        return fiber;
      case 'sodium_mg':
        return sodium;
      case 'cholesterol_mg':
        return cholesterol;
      case 'iron_mg':
        return iron;
      case 'zinc_mg':
        return zinc;
      default:
        return null;
    }
  }

  double? get addedSugarPerServing => perServingOrNull('added_sugar_g');
  bool get hasAddedSugarData => addedSugarPerServing != null;

  /// name + aliases, used for search and promise matching.
  List<String> get phrases => [name, ...aliases];

  FoodItem scaled(double factor, {String? newId, String? newName, bool asCustom = false}) => FoodItem(
        id: newId ?? id,
        sourceType: asCustom ? 'custom' : sourceType,
        category: category,
        name: newName ?? name,
        aliases: aliases,
        unit: unit,
        kcal: (kcal * factor).roundToDouble(),
        protein: double.parse((protein * factor).toStringAsFixed(1)),
        carbs: double.parse((carbs * factor).toStringAsFixed(1)),
        fat: double.parse((fat * factor).toStringAsFixed(1)),
        satFat: double.parse((satFat * factor).toStringAsFixed(2)),
        sugar: double.parse((sugar * factor).toStringAsFixed(1)),
        fiber: double.parse((fiber * factor).toStringAsFixed(1)),
        sodium: double.parse((sodium * factor).toStringAsFixed(1)),
        cholesterol: double.parse((cholesterol * factor).toStringAsFixed(1)),
        iron: double.parse((iron * factor).toStringAsFixed(2)),
        zinc: double.parse((zinc * factor).toStringAsFixed(2)),
        tags: tags,
        veg: veg,
        custom: asCustom || custom,
        gramsPerUnit: gramsPerUnit,
        group: group,
        diet: diet,
        dairy: dairy,
        confidence: confidence,
        servingG: servingG == null ? null : servingG! * factor,
        askHomeOrOutside: askHomeOrOutside,
        servingFlag: servingFlag,
        per100g: per100g,
      );

  factory FoodItem.custom({
    required String name,
    required double kcal,
    double protein = 0,
    double carbs = 0,
    double fat = 0,
    double satFat = 0,
    double sugar = 0,
    double fiber = 0,
    double sodium = 0,
    double cholesterol = 0,
    double iron = 0,
    double zinc = 0,
    String unit = 'serving',
    List<String> tags = const [],
  }) =>
      FoodItem(
        id: 'cu_${newId()}',
        sourceType: 'custom',
        name: name,
        unit: unit,
        kcal: kcal,
        protein: protein,
        carbs: carbs,
        fat: fat,
        satFat: satFat,
        sugar: sugar,
        fiber: fiber,
        sodium: sodium,
        cholesterol: cholesterol,
        iron: iron,
        zinc: zinc,
        tags: tags,
        custom: true,
      );

  // Supports both the symmetric 11-nutrient format (`m: {...}`) and legacy flat format.
  factory FoodItem.fromJson(Map<String, dynamic> j) {
    final m = j['m'] is Map ? Map<String, dynamic>.from(j['m'] as Map) : null;
    double numVal(String mKey, String flatKey) {
      final v = m != null ? m[mKey] : j[flatKey];
      return v is num ? v.toDouble() : 0.0;
    }

    return FoodItem(
      id: j['id'] as String,
      sourceType: (j['source_type'] ?? ((j['cu'] ?? false) ? 'custom' : 'cooked')) as String,
      category: (j['cat'] ?? '') as String,
      name: j['n'] as String,
      aliases: ((j['a'] ?? const []) as List).map((e) => e.toString()).toList(),
      unit: (j['u'] ?? 'serving') as String,
      kcal: numVal('kcal', 'k'),
      protein: numVal('p', 'p'),
      carbs: numVal('c', 'c'),
      fat: numVal('f', 'f'),
      satFat: numVal('sf', 'sf'),
      sugar: numVal('su', 'su'),
      fiber: numVal('fb', 'fb'),
      sodium: numVal('na', 'na'),
      cholesterol: numVal('ch', 'ch'),
      iron: numVal('fe', 'fe'),
      zinc: numVal('zn', 'zn'),
      tags: ((j['t'] ?? const []) as List).map((e) => e.toString()).toList(),
      veg: (j['v'] ?? true) as bool,
      custom: (j['cu'] ?? false) as bool,
      gramsPerUnit: j['g'] == null ? null : (j['g'] as num).toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'source_type': sourceType,
        if (category.isNotEmpty) 'cat': category,
        'n': name,
        'a': aliases,
        'u': unit,
        'k': kcal,
        'p': protein,
        'c': carbs,
        'f': fat,
        if (satFat != 0) 'sf': satFat,
        if (sugar != 0) 'su': sugar,
        if (fiber != 0) 'fb': fiber,
        if (sodium != 0) 'na': sodium,
        if (cholesterol != 0) 'ch': cholesterol,
        if (iron != 0) 'fe': iron,
        if (zinc != 0) 'zn': zinc,
        't': tags,
        'v': veg,
        'cu': custom,
        if (gramsPerUnit != null) 'g': gramsPerUnit,
        if (group.isNotEmpty) 'grp': group,
        if (servingG != null) 'sg': servingG,
      };

  static const List<String> v2NutrientKeys = [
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

  /// Builds a [FoodItem] from one row of `aarogya_foods_v2_per100g.csv`.
  factory FoodItem.fromV2CsvRow(Map<String, String> row) {
    double? opt(String key) {
      final raw = row[key]?.trim() ?? '';
      if (raw.isEmpty) return null;
      return double.tryParse(raw);
    }

    final id = (row['id'] ?? '').trim();
    final name = (row['name'] ?? '').trim();
    final group = (row['group'] ?? '').trim();
    final diet = (row['diet'] ?? 'Veg').trim();
    final dairy = (row['dairy'] ?? 'Unknown').trim();
    final confidence = (row['confidence'] ?? 'B').trim();
    final serving = (row['serving'] ?? 'serving').trim();
    final servingG = opt('serving_g') ?? 100.0;
    final askHome = (row['ask_home_or_outside'] ?? '').trim().toLowerCase() == 'yes';
    final servingFlag = (row['serving_flag'] ?? '').trim();

    final per100 = <String, double?>{
      for (final k in v2NutrientKeys) k: opt(k),
    };

    double perServ(String key) {
      final v = per100[key];
      return v == null ? 0.0 : v * servingG / 100.0;
    }

    final kcalServ = per100['kcal'] != null
        ? perServ('kcal')
        : (opt('kcal_per_serving') ?? 0.0);

    final gLow = group.toLowerCase();
    final sourceType = gLow == 'packaged'
        ? 'packaged'
        : (gLow.startsWith('raw:') ? 'raw' : 'cooked');

    final tags = <String>[];
    if (gLow == 'sweets & desserts') tags.add('sweet');
    if (gLow == 'fried snacks') tags.add('fried');
    if (gLow == 'beverage' && (per100['added_sugar_g'] ?? 0) >= 2.0) {
      tags.add('sugary_drink');
    }
    if (gLow == 'raw: fruits') tags.add('fruit');
    if (gLow.contains('vegetable') || gLow == 'salad & raita') tags.add('vegetable');
    if (gLow.contains('dal') || gLow.contains('legume')) tags.add('pulse');
    if (diet == 'Contains egg' || gLow.contains('egg')) tags.add('egg');
    if (diet == 'Non-veg') tags.add('meat');

    final unitLabel = serving.isEmpty
        ? '${servingG.round()} g'
        : (serving.contains('g') ? serving : '$serving (${servingG.round()} g)');

    return FoodItem(
      id: id,
      sourceType: sourceType,
      category: _mapGroupToCategory(group),
      name: name,
      unit: unitLabel,
      kcal: kcalServ,
      protein: perServ('protein_g'),
      carbs: perServ('carb_g'),
      fat: perServ('fat_g'),
      satFat: perServ('sat_fat_g'),
      sugar: perServ('total_sugar_g'),
      fiber: perServ('fibre_g'),
      sodium: perServ('sodium_mg'),
      cholesterol: perServ('cholesterol_mg'),
      iron: perServ('iron_mg'),
      zinc: perServ('zinc_mg'),
      tags: tags,
      veg: diet == 'Veg',
      gramsPerUnit: servingG,
      group: group,
      diet: diet,
      dairy: dairy,
      confidence: confidence,
      servingG: servingG,
      askHomeOrOutside: askHome,
      servingFlag: servingFlag,
      per100g: per100,
    );
  }

  static String _mapGroupToCategory(String group) {
    final g = group.toLowerCase();
    if (g == 'roti & bread') return 'roti_bread';
    if (g == 'dal & legumes') return 'dal_curry';
    if (g == 'sabzi & curry') return 'sabji';
    if (g == 'rice & one-pot') return 'rice_grain';
    if (g == 'beverage') return 'beverage';
    if (g == 'sweets & desserts') return 'sweet';
    if (g == 'fried snacks') return 'snack';
    if (g == 'breakfast & snacks') return 'breakfast';
    if (g.contains('fruit')) return 'fruit';
    if (g.contains('vegetable') || g == 'salad & raita') return 'vegetable';
    if (g.contains('milk')) return 'dairy';
    return g.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  }
}
