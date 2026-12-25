/// Central configuration for all food modifier estimates and applicability rules.
///
/// All numeric estimates live here so they can be tuned in one place without
/// touching calculation logic or duplicating foods in the database.
class FoodModifiersConfig {
  const FoodModifiersConfig._();

  // ---------------------------------------------------------------------------
  // Sugar (1 tsp = 4 g sugar = 16 kcal)
  // ---------------------------------------------------------------------------
  static const double sugarGramsPerTsp = 4.0;
  static const double sugarKcalPerGram = 4.0; // 1 tsp -> 16 kcal
  static const List<double> sugarTspPresets = [0, 1, 2, 3];

  // ---------------------------------------------------------------------------
  // Ghee / Butter on top (1 tsp = 4 g fat = 36 kcal)
  // ---------------------------------------------------------------------------
  static const double gheeGramsPerTsp = 4.0;
  static const double gheeFatGramsPerTsp = 4.0;
  static const double gheeKcalPerTsp = 36.0;
  static const List<double> gheeTspPresets = [0, 0.5, 1, 2];

  /// Fallback ghee nutrient values per 100 g (matches CSV row id=1555 "Ghee")
  /// when the Ghee row isn't passed in.
  static const double gheeFallbackKcalPer100g = 900.0;
  static const double gheeFallbackFatPer100g = 100.0;
  static const double gheeFallbackSatFatPer100g = 71.02;
  static const double gheeFallbackMufaPer100g = 26.44;
  static const double gheeFallbackPufaPer100g = 2.54;
  static const String gheeFoodId = '1555';

  // ---------------------------------------------------------------------------
  // Oil level (1 tsp = 4 g fat = 36 kcal)
  // ---------------------------------------------------------------------------
  static const double oilGramsPerTsp = 4.0;
  static const double oilKcalPerTsp = 36.0;

  // ---------------------------------------------------------------------------
  // Salt (sodium in mg)
  // ---------------------------------------------------------------------------
  static const double saltSodiumDeltaMg = 580.0;

  // ---------------------------------------------------------------------------
  // Portion presets (multiplier on serving_g)
  // ---------------------------------------------------------------------------
  static const double portionSmall = 0.75;
  static const double portionRegular = 1.0;
  static const double portionLarge = 1.5;

  // ---------------------------------------------------------------------------
  // Where eaten (extra fat in grams; 1 g fat = 9 kcal)
  // ---------------------------------------------------------------------------
  static const double fatKcalPerGram = 9.0;
  static const double outsideHomeFatG = 0.0;
  static const double outsideCanteenLightFatG = 3.0; // dal, sabzi, roti, breakfast
  static const double outsideCanteenRichFatG = 5.0; // rich gravy, rice, snacks
  static const double outsideRestaurantLightFatG = 7.0;
  static const double outsideRestaurantRichFatG = 12.0;

  // ---------------------------------------------------------------------------
  // Auto-default promotion threshold ("My <food>")
  // ---------------------------------------------------------------------------
  static const int defaultPromotionThreshold = 2;

  // ---------------------------------------------------------------------------
  // Applicability by food group / name
  // ---------------------------------------------------------------------------

  static bool supportsSugar(String group, String name) {
    final g = group.toLowerCase();
    final n = name.toLowerCase();
    return g == 'beverage' ||
        g.contains('milk') ||
        n.contains('shake') ||
        n.contains('tea') ||
        n.contains('chai') ||
        n.contains('coffee') ||
        n.contains('lassi') ||
        n.contains('juice') ||
        n.contains('smoothie') ||
        n.contains('sharbat') ||
        n.contains('nimbu');
  }

  static bool supportsGhee(String group, String name) {
    final g = group.toLowerCase();
    final n = name.toLowerCase();
    return g == 'roti & bread' ||
        g == 'rice & one-pot' ||
        g == 'dal & legumes' ||
        n.contains('roti') ||
        n.contains('chapati') ||
        n.contains('phulka') ||
        n.contains('paratha') ||
        n.contains('bhakri') ||
        n.contains('rice') ||
        n.contains('khichdi') ||
        n.contains('pulao') ||
        n.contains('dal');
  }

  static bool supportsOilLevel(String group, String name) {
    final g = group.toLowerCase();
    final n = name.toLowerCase();
    return g == 'sabzi & curry' ||
        g == 'dal & legumes' ||
        g == 'non-veg mains' ||
        g == 'breakfast & snacks' ||
        g == 'fried snacks' ||
        g == 'rice & one-pot' ||
        g == 'pasta, noodles & continental' ||
        n.contains('sabzi') ||
        n.contains('curry') ||
        n.contains('bhaji') ||
        n.contains('masala') ||
        n.contains('dal') ||
        n.contains('poha') ||
        n.contains('upma');
  }

  static bool supportsSalt(String group) {
    final g = group.toLowerCase();
    if (g == 'beverage' ||
        g == 'sweets & desserts' ||
        g == 'raw: fruits' ||
        g == 'raw: sugars' ||
        g == 'raw: edible oils and fats') {
      return false;
    }
    return true;
  }

  /// Whether a food is considered "rich gravy / rice / snacks" for outside-food
  /// canteen/restaurant extra fat calculation (vs dal/sabzi/roti/breakfast).
  static bool isRichOutsideCategory(String group, String name) {
    final g = group.toLowerCase();
    final n = name.toLowerCase();
    if (g == 'rice & one-pot' ||
        g == 'fried snacks' ||
        g == 'non-veg mains' ||
        g == 'pasta, noodles & continental') {
      return true;
    }
    return n.contains('butter') ||
        n.contains('makhani') ||
        n.contains('korma') ||
        n.contains('biryani') ||
        n.contains('pulao') ||
        n.contains('paneer') ||
        n.contains('malai') ||
        n.contains('samosa') ||
        n.contains('pakora') ||
        n.contains('kachori') ||
        n.contains('bhature') ||
        n.contains('puri');
  }
}
