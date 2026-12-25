import 'package:flutter_test/flutter_test.dart';

import 'package:arogyacharya/logic/nutrition_calc.dart';
import 'package:arogyacharya/models/user_profile.dart';

void main() {
  test('NutritionCalc computes valid baseline targets for adult profile', () {
    const profile = UserProfile(
      name: 'Test User',
      age: 26,
      sex: 'male',
      heightCm: 175,
      weightKg: 78,
      targetWeightKg: 75,
      activity: 'light',
      goal: 'lose',
      weeklyRateKg: 0.7,
      vegetarian: false,
      why: 'Stay fit',
      weakMoments: 'Late night',
    );
    final t = NutritionCalc.targets(profile);
    expect(t.bmr, greaterThan(1500));
    expect(t.calories, greaterThanOrEqualTo(1500));
    expect(t.protein, greaterThanOrEqualTo(50));
    expect(t.sugarMax, greaterThanOrEqualTo(15));
  });
}
