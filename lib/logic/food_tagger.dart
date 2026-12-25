import '../core/text_utils.dart';
import 'food_search.dart';

/// Guesses tags (fried, junk, sweet, protein ...) for a food that is not in the
/// list, from its name. Plain keyword rules plus the closest food in the list,
/// so the same name always gets the same tags. The tags feed the good / okay /
/// bad label and the healthy / moderate / risky rating.
class FoodTagger {
  static const Map<String, List<String>> _keywords = {
    'fried': [
      'fried', 'fry', 'fries', 'pakora', 'pakoda', 'pakode', 'bhaji', 'bhajiya', 'vada',
      'vadai', 'samosa', 'kachori', 'puri', 'poori', 'bhature', 'bhatura', 'nuggets',
      'tikki', 'cutlet', 'crispy', 'tempura', 'spring roll', 'chips', 'namkeen', 'sev',
      'mathri', 'bonda', 'bajji',
    ],
    'junk': [
      'pizza', 'burger', 'maggi', 'noodles', 'hotdog', 'hot dog', 'nachos', 'chips',
      'fries', 'kurkure', 'instant', 'fast food', 'frankie',
    ],
    'sweet': [
      'cake', 'pastry', 'mithai', 'sweet', 'halwa', 'gulab jamun', 'jalebi', 'ladoo',
      'laddu', 'barfi', 'burfi', 'ice cream', 'icecream', 'brownie', 'cookie', 'biscuit',
      'chocolate', 'candy', 'donut', 'doughnut', 'rasgulla', 'peda', 'rabri', 'kulfi',
      'kheer', 'dessert', 'pudding',
    ],
    'sugary_drink': [
      'cola', 'coke', 'pepsi', 'soda', 'sprite', 'fanta', 'thums up', 'energy drink',
      'cold drink', 'soft drink', 'milkshake', 'shake',
    ],
    'alcohol': [
      'beer', 'wine', 'whisky', 'whiskey', 'vodka', 'rum', 'gin', 'alcohol', 'cocktail',
      'scotch', 'brandy', 'tequila',
    ],
    'protein': ['egg', 'eggs', 'chicken', 'fish', 'paneer', 'tofu', 'soya', 'whey', 'mutton', 'prawn'],
    'vegetable': ['salad', 'sabzi', 'sabji', 'vegetable', 'veggies', 'soup'],
    'pulse': ['sprouts', 'dal', 'daal', 'chana', 'rajma', 'chole', 'moong', 'lentil'],
    'fruit': ['fruit', 'apple', 'mango', 'orange', 'papaya', 'watermelon', 'grapes', 'pomegranate', 'guava'],
  };

  static List<String> guess(String name, FoodSearch search) {
    final n = normalize(name);
    final words = tokens(name).toSet();
    final out = <String>{};
    _keywords.forEach((tag, list) {
      for (final k in list) {
        final hit = k.contains(' ') ? n.contains(k) : words.contains(k);
        if (hit) {
          out.add(tag);
          break;
        }
      }
    });
    final m = search.search(name, limit: 1);
    if (m.isNotEmpty && m.first.score >= 0.5) out.addAll(m.first.food.tags);
    return out.toList();
  }
}
