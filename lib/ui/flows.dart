import 'package:flutter/material.dart';

import '../core/text_utils.dart';
import '../logic/food_search.dart';
import '../state/app_state.dart';

/// Dialog to add a food that is not in the list, with the calories typed in.
/// Returns true if a food was added.
Future<bool> showCustomFoodDialog(
  BuildContext context,
  AppState state, {
  String name = '',
  double qty = 1,
}) async {
  final nameC = TextEditingController(text: name);
  final kcalC = TextEditingController();
  final protC = TextEditingController();
  final qtyC = TextEditingController(text: fmtNum(qty));
  var quality = 'ok';
  String? error;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        scrollable: true,
        title: const Text('Add a food'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: nameC,
                decoration: const InputDecoration(labelText: 'Food name')),
            const SizedBox(height: 8),
            TextField(
                controller: kcalC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Calories for ONE serving (kcal)',
                    helperText: 'Check the pack, or search the food online')),
            const SizedBox(height: 8),
            TextField(
                controller: protC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration:
                    const InputDecoration(labelText: 'Protein in one serving (g), optional')),
            const SizedBox(height: 8),
            TextField(
                controller: qtyC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'How many servings did you eat?')),
            const SizedBox(height: 14),
            Align(
                alignment: Alignment.centerLeft,
                child: Text('What kind of food is it?',
                    style: Theme.of(ctx).textTheme.labelLarge)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: 'good',
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text('Good', maxLines: 1)),
                ),
                ButtonSegment(
                  value: 'ok',
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text('Okay', maxLines: 1)),
                ),
                ButtonSegment(
                  value: 'bad',
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text('Bad', maxLines: 1)),
                ),
              ],
              selected: {quality},
              onSelectionChanged: (s) => setS(() => quality = s.first),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Skip')),
          FilledButton(
            onPressed: () {
              final k = double.tryParse(kcalC.text.trim());
              if (nameC.text.trim().isEmpty || k == null || k <= 0 || k > 5000) {
                setS(() => error = 'Enter a name and calories between 1 and 5000.');
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );

  if (ok == true) {
    await state.addCustomAndLog(
      name: nameC.text.trim(),
      kcalPerServing: double.parse(kcalC.text.trim()),
      protein: double.tryParse(protC.text.trim()) ?? 0,
      quality: quality,
      qty: double.tryParse(qtyC.text.trim()) ?? 1,
    );
    return true;
  }
  return false;
}

/// For each item the food list could not find, ask for its calories.
Future<void> handleUnmatched(BuildContext context, AppState state, List<String> items) async {
  for (final raw in items) {
    if (!context.mounted) return;
    final parsed = FoodSearch.parseEntries(raw);
    final name = parsed.isEmpty ? raw : parsed.first.query;
    final qty = parsed.isEmpty ? 1.0 : parsed.first.qty;
    await showCustomFoodDialog(context, state, name: name, qty: qty);
  }
}

String sourceLabel(String source) {
  switch (source) {
    case 'gemini':
      return 'Gemini';
    case 'groq':
      return 'Groq';
    case 'openrouter':
      return 'OpenRouter';
    case 'custom':
      return 'Your model';
    case 'offline':
      return 'Offline coach';
    default:
      return '';
  }
}
