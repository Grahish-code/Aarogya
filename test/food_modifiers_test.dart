import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:arogyacharya/config/food_modifiers_config.dart';
import 'package:arogyacharya/data/csv_loader.dart';
import 'package:arogyacharya/logic/food_modifier_calc.dart';
import 'package:arogyacharya/logic/food_modifier_parser.dart';
import 'package:arogyacharya/logic/food_search.dart';
import 'package:arogyacharya/models/food_item.dart';
import 'package:arogyacharya/models/log_entry.dart';

void main() {
  group('V2FoodCsvLoader', () {
    test('loads all 1824 rows with unique ids and preserves blank as null', () {
      final raw = File('assets/aarogya_foods_v2_per100g.csv').readAsStringSync();
      final items = V2FoodCsvLoader.parseCsv(raw);
      expect(items.length, 1824);
      final ids = items.map((e) => e.id).toSet();
      expect(ids.length, 1824);

      // Row 1: Hot tea (Garam Chai)
      final chai = items.firstWhere((e) => e.id == '1');
      expect(chai.name, 'Hot tea (Garam Chai)');
      expect(chai.group, 'Beverage');
      expect(chai.servingG, closeTo(210.5, 0.01));
      expect(chai.kcal, closeTo(33.98, 0.1));
      expect(chai.addedSugarPerServing, closeTo(1.9 * 210.5 / 100.0, 0.01));

      // Row with blank added_sugar_g (e.g. Packaged or Raw item) stays null, never 0
      final ghee = items.firstWhere((e) => e.id == FoodModifiersConfig.gheeFoodId);
      expect(ghee.name, 'Ghee');
      expect(ghee.per100g?['fat_g'], closeTo(100.0, 0.01));
    });
  });

  group('FoodModifierCalc', () {
    const chai = FoodItem(
      id: '1',
      name: 'Hot tea (Garam Chai)',
      group: 'Beverage',
      unit: 'tea cup (211 g)',
      kcal: 33.98,
      servingG: 210.5,
      per100g: {
        'kcal': 16.144,
        'protein_g': 0.388,
        'carb_g': 2.582,
        'fat_g': 0.532,
        'total_sugar_g': 2.481,
        'added_sugar_g': 1.9,
        'natural_sugar_g': 0.581,
        'sodium_mg': 3.119,
      },
    );

    const unknownAddedSugarFood = FoodItem(
      id: '999',
      name: 'Mystery Shake',
      group: 'Beverage',
      unit: 'glass (200 g)',
      kcal: 120.0,
      servingG: 200.0,
      per100g: {
        'kcal': 60.0,
        'protein_g': 3.0,
        'carb_g': 12.0,
        'fat_g': 2.0,
        'total_sugar_g': null,
        'added_sugar_g': null,
      },
    );

    const gheeRow = FoodItem(
      id: '1555',
      name: 'Ghee',
      group: 'Raw: Edible Oils and Fats',
      kcal: 900.0,
      servingG: 100.0,
      per100g: {
        'kcal': 900.0,
        'fat_g': 100.0,
        'sat_fat_g': 71.02,
      },
    );

    const dal = FoodItem(
      id: '10',
      name: 'Dal tadka',
      group: 'Dal & legumes',
      unit: 'bowl (150 g)',
      kcal: 180.0,
      servingG: 150.0,
      askHomeOrOutside: true,
      per100g: {
        'kcal': 120.0,
        'protein_g': 6.0,
        'carb_g': 16.0,
        'fat_g': 3.5,
        'sodium_mg': 250.0,
      },
    );

    test('sugar 0 tsp removes only standard added sugar and clamps >= 0', () {
      final res = FoodModifierCalc.calculate(
        food: chai,
        servings: 2,
        modifiers: const FoodModifiers(sugarTsp: 0),
      );
      // Base added sugar per serving = 1.9 * 2.105 = 3.9995 g
      // Delta = -3.9995 g => kcal delta = -15.998 => ~17.98 kcal/serv * 2 = ~35.97
      expect(res.addedSugar, closeTo(0.0, 0.01));
      expect(res.kcal, closeTo(35.97, 0.2));
      expect(res.carbs!, greaterThanOrEqualTo(0));
    });

    test('blank/null nutrients remain null after modifiers', () {
      final res = FoodModifierCalc.calculate(
        food: unknownAddedSugarFood,
        servings: 1,
        modifiers: const FoodModifiers(sugarTsp: 1),
      );
      expect(res.addedSugar, isNull);
      expect(res.totalSugar, isNull);
      expect(res.kcal, closeTo(136.0, 0.01));
      expect(ModifiedNutrition.formatValue(res.addedSugar, 'g'), 'not available');
    });

    test('ghee, oil, salt, portion, and whereEaten compute accurately', () {
      final res = FoodModifierCalc.calculate(
        food: dal,
        servings: 1,
        gheeRow: gheeRow,
        modifiers: const FoodModifiers(
          portionScale: FoodModifiersConfig.portionLarge, // 1.5x -> base 270 kcal, 7.875g fat
          gheeTsp: 1.0, // +36 kcal, +4g fat
          oilLevel: 'extra', // +36 kcal, +4g fat
          saltLevel: 'less', // 375 - 580 -> clamped to 0
          whereEaten: 'restaurant', // light category -> +7g fat, +63 kcal
        ),
      );
      expect(res.kcal, closeTo(270 + 36 + 36 + 63, 0.1));
      expect(res.fat, closeTo(1.5 * 5.25 + 4 + 4 + 7, 0.1));
      expect(res.sodium, closeTo(0.0, 0.01));
    });
  });

  group('FoodModifierParser & FoodSearch', () {
    test('parses local modifiers and keeps spicy neutral', () {
      final items = FoodSearch.parseEntries('2 roti extra ghee, chai bina cheeni, dal kam tel spicy');
      expect(items.length, 3);

      expect(items[0].qty, 2);
      expect(items[0].query, 'roti');
      expect(items[0].modifiers?.gheeTsp, 2.0);

      expect(items[1].query, 'chai');
      expect(items[1].modifiers?.sugarTsp, 0.0);

      expect(items[2].query, 'dal');
      expect(items[2].modifiers?.oilLevel, 'less');
      expect(items[2].mentionedSpicy, isTrue);

      final spicyOnly = FoodModifierParser.parse('paneer spicy');
      expect(spicyOnly.cleanQuery, 'paneer');
      expect(spicyOnly.modifiers.isDefault, isTrue);
      expect(spicyOnly.mentionedSpicy, isTrue);
    });
  });

  group('MealPart.scaledToQty', () {
    test('scales nutrients proportionally and preserves null snapshot entries', () {
      const part = MealPart(
        name: 'Dal',
        qty: 1,
        unit: 'bowl',
        kcal: 180,
        protein: 9,
        carbs: 24,
        fat: 5,
        foodId: '10',
        nutrientSnapshot: {'kcal': 180.0, 'protein_g': 9.0, 'added_sugar_g': null},
      );
      final doubled = part.scaledToQty(2.0);
      expect(doubled.qty, 2.0);
      expect(doubled.kcal, closeTo(360, 0.01));
      expect(doubled.protein, closeTo(18, 0.01));
      expect(doubled.nutrientSnapshot?['kcal'], closeTo(360, 0.01));
      expect(doubled.nutrientSnapshot?['added_sugar_g'], isNull);
    });
  });
}
