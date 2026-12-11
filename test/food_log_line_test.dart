import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/data/api/api_models.dart';
import 'package:health_buddy/features/food/presentation/pages/food_screen.dart';

MealLog _log({double? grams, String unit = 'g', double servings = 1}) => MealLog(
  id: 1,
  loggedOn: '2026-11-06',
  mealTime: 'lunch',
  name: 'Es teh manis',
  category: 'drink',
  servings: servings,
  grams: grams,
  unit: unit,
  caloriesKcal: 90,
  proteinG: 0,
  carbsG: 22,
  fatG: 0,
  labels: const [],
);

void main() {
  test('a drink from a photo shows ml in the diary', () {
    expect(mealLogDetails(_log(grams: 250, unit: 'ml')), endsWith(' · 250 ml'));
  });

  test('food from a photo shows grams, others show servings', () {
    expect(mealLogDetails(_log(grams: 150)), endsWith(' · 150 g'));
    expect(mealLogDetails(_log(servings: 1.5)), endsWith(' · 1.5×'));
  });
}
