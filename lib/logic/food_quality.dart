import '../models/food_item.dart';

/// Good / ok / bad calories. A fixed rule, so the same food always gets the
/// same label. The AI never decides this.
///
///   bad  : tagged sweet, fried, sugary_drink, alcohol or junk
///   good : tagged whole, protein, fruit, vegetable or pulse,
///          or protein gives at least 20% of its calories
///   ok   : everything else (plain rice, roti, bread ...)
class FoodQuality {
  static const Set<String> badTags = {'sweet', 'fried', 'sugary_drink', 'alcohol', 'junk'};
  static const Set<String> goodTags = {'whole', 'protein', 'fruit', 'vegetable', 'pulse'};

  static String classify(FoodItem f) => classifyParts(f.tags, f.kcal, f.protein);

  static String classifyParts(List<String> tags, double kcal, double protein) {
    if (tags.any(badTags.contains)) return 'bad';
    if (tags.any(goodTags.contains)) return 'good';
    if (kcal >= 40 && protein * 4 / kcal >= 0.20) return 'good';
    return 'ok';
  }

  static String label(String q) => q == 'good' ? 'Good' : (q == 'bad' ? 'Bad' : 'Okay');
}
