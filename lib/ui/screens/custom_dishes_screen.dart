import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/text_utils.dart';
import '../../logic/food_quality.dart';
import '../../logic/food_search.dart';
import '../../logic/food_tagger.dart';
import '../../models/food_item.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class CustomDishesScreen extends StatelessWidget {
  const CustomDishesScreen({super.key});

  Future<void> _openManualEditor(BuildContext context, AppState s, {FoodItem? existing}) async {
    final saved = await showModalBottomSheet<FoodItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _EditDishSheet(existing: existing),
    );
    if (saved != null) {
      await s.saveCustomDish(saved);
    }
  }

  Future<void> _openRecipeBuilder(BuildContext context, AppState s) async {
    final res = await Navigator.push<RecipeSaveResult>(
      context,
      MaterialPageRoute(builder: (_) => const RecipeBuilderScreen()),
    );
    if (res != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.logged
                ? 'Saved "${res.dish.name}" and logged it for today.'
                : 'Saved "${res.dish.name}" to your dishes.',
          ),
        ),
      );
    }
  }

  Future<void> _logNow(BuildContext context, AppState s, FoodItem f) async {
    await s.addFoodDirect(f, 1, 'snack');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Logged "${f.name}" (${f.kcal.round()} kcal).')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final dishes = s.customFoods.reversed.toList();
    final tt = Theme.of(context).textTheme;

    return AarogyaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('My Custom Dishes'),
        actions: [
          IconButton(
            tooltip: 'Build from Recipe',
            icon: const Icon(Icons.soup_kitchen_outlined),
            onPressed: () => _openRecipeBuilder(context, s),
          ),
          IconButton(
            tooltip: 'Add Manual Dish',
            icon: const Icon(Icons.add),
            onPressed: () => _openManualEditor(context, s),
          ),
        ],
      ),
      body: dishes.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.restaurant_menu, size: 48),
                    const SizedBox(height: 12),
                    Text('No custom dishes yet', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(
                      'Create your own homemade dishes by combining raw ingredients (Recipe Builder) or entering nutrition manually. They become part of your searchable food database.',
                      textAlign: TextAlign.center,
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _openRecipeBuilder(context, s),
                          icon: const Icon(Icons.soup_kitchen),
                          label: const Text('Build from Recipe'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _openManualEditor(context, s),
                          icon: const Icon(Icons.edit),
                          label: const Text('Add Manually'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
              children: [
                for (final f in dishes) ...[
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _dot(FoodQuality.classify(f)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(f.name,
                                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            ),
                            Text('${f.kcal.round()} kcal',
                                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'per ${f.unit}  ·  P ${fmtNum(f.protein, 1)}g  |  C ${fmtNum(f.carbs, 1)}g  |  F ${fmtNum(f.fat, 1)}g  |  Sugar ${fmtNum(f.sugar, 1)}g',
                          style: tt.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 4,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton.icon(
                              onPressed: () => _logNow(context, s, f),
                              icon: const Icon(Icons.add_circle_outline, size: 18),
                              label: const Text('Log'),
                            ),
                            TextButton.icon(
                              onPressed: () => _openManualEditor(context, s, existing: f),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: const Text('Edit'),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(Icons.delete_outline, size: 20),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Delete custom dish?'),
                                    content: Text('Remove "${f.name}" from your custom dishes?'),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(ctx, false),
                                          child: const Text('Cancel')),
                                      FilledButton(
                                          onPressed: () => Navigator.pop(ctx, true),
                                          child: const Text('Delete')),
                                    ],
                                  ),
                                );
                                if (ok == true) await s.deleteCustomDish(f.id);
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
      floatingActionButton: dishes.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'recipe_fab',
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  onPressed: () => _openRecipeBuilder(context, s),
                  icon: const Icon(Icons.soup_kitchen_rounded),
                  label: const Text('New Recipe', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'manual_fab',
                  tooltip: 'Add Manual Dish',
                  onPressed: () => _openManualEditor(context, s),
                  child: const Icon(Icons.edit_rounded),
                ),
              ],
            ),
      ),
    );
  }

  Widget _dot(String q) {
    final c = q == 'good' ? Mq.good : (q == 'bad' ? Mq.bad : Mq.ok);
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c),
    );
  }
}

// ------------------------------------------------------------ Recipe Builder
class _RecipePart {
  final FoodItem rawFood;
  double grams;
  final bool estimated;
  _RecipePart(this.rawFood, this.grams, {this.estimated = false});
}

/// Result returned when leaving [RecipeBuilderScreen] after saving a dish.
class RecipeSaveResult {
  final FoodItem dish;
  final bool logged;
  const RecipeSaveResult(this.dish, {required this.logged});
}

/// Two ways to create a custom dish:
/// 1) By Dish Name: AI looks up nutrition and lets the user edit or save.
/// 2) From Recipe: Natural-language recipe or manual raw-ingredient picker
///    matched against raw_foods.json (estimating missing items via AI).
class RecipeBuilderScreen extends StatefulWidget {
  final bool logAfterSave;
  final String? initialMeal;
  const RecipeBuilderScreen({super.key, this.logAfterSave = false, this.initialMeal});

  @override
  State<RecipeBuilderScreen> createState() => _RecipeBuilderScreenState();
}

class _RecipeBuilderScreenState extends State<RecipeBuilderScreen> {
  String _mode = 'lookup'; // lookup | recipe
  final _name = TextEditingController();
  final _unit = TextEditingController(text: 'bowl');
  final _servings = TextEditingController(text: '1');
  final _search = TextEditingController();
  final _nlRecipe = TextEditingController();
  final List<_RecipePart> _parts = [];

  // Editable fields for Option 1 (By Dish Name)
  FoodItem? _lookedUpBase;
  final _kcal = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _sugar = TextEditingController();
  final _fiber = TextEditingController();
  final _satFat = TextEditingController();
  final _sodium = TextEditingController();
  final _chol = TextEditingController();

  bool _aiBusy = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _name,
      _unit,
      _servings,
      _search,
      _nlRecipe,
      _kcal,
      _protein,
      _carbs,
      _fat,
      _sugar,
      _fiber,
      _satFat,
      _sodium,
      _chol,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _servingCount {
    final v = double.tryParse(_servings.text.trim()) ?? 1;
    return v <= 0 ? 1 : v;
  }

  Future<void> _fetchByDishName(AppState s) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a dish name first.')));
      return;
    }
    setState(() => _aiBusy = true);
    final res = await s.lookupDishOnline(name, _unit.text.trim());
    if (!mounted) return;
    setState(() => _aiBusy = false);
    if (res == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not fetch nutrition. Check internet / AI settings or use From Recipe.')),
      );
      return;
    }
    setState(() {
      _lookedUpBase = res;
      _kcal.text = fmtNum(res.kcal, 0);
      _protein.text = fmtNum(res.protein, 1);
      _carbs.text = fmtNum(res.carbs, 1);
      _fat.text = fmtNum(res.fat, 1);
      _sugar.text = fmtNum(res.sugar, 1);
      _fiber.text = fmtNum(res.fiber, 1);
      _satFat.text = fmtNum(res.satFat, 1);
      _sodium.text = fmtNum(res.sodium, 0);
      _chol.text = fmtNum(res.cholesterol, 0);
    });
  }

  Future<void> _parseNlRecipe(AppState s) async {
    final txt = _nlRecipe.text.trim();
    if (txt.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Describe your recipe first.')));
      return;
    }
    setState(() => _aiBusy = true);
    final res = await s.parseRecipeFromText(txt);
    if (!mounted) return;
    setState(() => _aiBusy = false);
    if (res == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not parse recipe. Check internet / AI settings or add ingredients below.')),
      );
      return;
    }
    setState(() {
      _servings.text = fmtNum(res.servings, 1);
      _unit.text = res.unit;
      _parts
        ..clear()
        ..addAll(res.parts.map((p) => _RecipePart(p.food, p.grams, estimated: p.estimated)));
    });
  }

  Future<void> _addIngredient(FoodItem raw) async {
    final gCtrl = TextEditingController(text: '100');
    final grams = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(raw.name),
        content: TextField(
          controller: gCtrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Weight used (grams)', suffixText: 'g'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(gCtrl.text.trim())),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (grams != null && grams > 0) {
      setState(() {
        _parts.add(_RecipePart(raw, grams));
        _search.clear();
      });
    }
  }

  FoodItem _computePerServing(AppState s) {
    final div = _servingCount;
    double sum(double Function(FoodItem f) sel) {
      var total = 0.0;
      for (final p in _parts) {
        total += sel(p.rawFood) * (p.grams / 100.0);
      }
      return total / div;
    }

    final name = _name.text.trim().isEmpty ? 'Homemade Dish' : _name.text.trim();
    final unit = _unit.text.trim().isEmpty ? 'serving' : _unit.text.trim();
    final tags = FoodTagger.guess(name, s.foodSearch);
    if (!tags.contains('whole')) tags.add('whole');

    return FoodItem(
      id: 'cu_${newId()}',
      sourceType: 'custom',
      category: 'sabji',
      name: name,
      unit: unit,
      kcal: sum((f) => f.kcal).roundToDouble(),
      protein: double.parse(sum((f) => f.protein).toStringAsFixed(1)),
      carbs: double.parse(sum((f) => f.carbs).toStringAsFixed(1)),
      fat: double.parse(sum((f) => f.fat).toStringAsFixed(1)),
      satFat: double.parse(sum((f) => f.satFat).toStringAsFixed(2)),
      sugar: double.parse(sum((f) => f.sugar).toStringAsFixed(1)),
      fiber: double.parse(sum((f) => f.fiber).toStringAsFixed(1)),
      sodium: double.parse(sum((f) => f.sodium).toStringAsFixed(1)),
      cholesterol: double.parse(sum((f) => f.cholesterol).toStringAsFixed(1)),
      iron: double.parse(sum((f) => f.iron).toStringAsFixed(2)),
      zinc: double.parse(sum((f) => f.zinc).toStringAsFixed(2)),
      tags: tags,
      veg: _parts.every((p) => p.rawFood.veg),
      custom: true,
    );
  }

  double _num(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  FoodItem _buildEditedLookup(AppState s) {
    final base = _lookedUpBase!;
    final name = _name.text.trim();
    final unit = _unit.text.trim().isEmpty ? base.unit : _unit.text.trim();
    return FoodItem(
      id: base.id,
      sourceType: 'custom',
      category: base.category,
      name: name,
      unit: unit,
      kcal: _num(_kcal),
      protein: _num(_protein),
      carbs: _num(_carbs),
      fat: _num(_fat),
      satFat: _num(_satFat),
      sugar: _num(_sugar),
      fiber: _num(_fiber),
      sodium: _num(_sodium),
      cholesterol: _num(_chol),
      iron: base.iron,
      zinc: base.zinc,
      tags: base.tags,
      veg: base.veg,
      custom: true,
    );
  }

  Future<void> _save(AppState s, {required bool logToday}) async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a dish name.')));
      return;
    }
    FoodItem dish;
    if (_mode == 'lookup') {
      if (_lookedUpBase == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tap Fetch Nutrition first.')));
        return;
      }
      dish = _buildEditedLookup(s);
    } else {
      if (_parts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Add at least one ingredient.')));
        return;
      }
      dish = _computePerServing(s);
    }

    setState(() => _saving = true);
    await s.saveCustomDish(dish);
    if (logToday) {
      await s.addFoodDirect(dish, 1, widget.initialMeal ?? 'snack');
    }
    if (mounted) Navigator.pop(context, RecipeSaveResult(dish, logged: logToday));
  }

  Widget _buildSaveButtons(AppState s) {
    final saveOnlyLabel = Text(
      widget.logAfterSave ? 'Save Dish Only' : 'Save to My Dishes',
      maxLines: 1,
    );
    const saveAndLogLabel = Text('Save & Log Today', maxLines: 1);

    final Widget saveOnlyBtn = widget.logAfterSave
        ? OutlinedButton(
            onPressed: _saving ? null : () => _save(s, logToday: false),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: FittedBox(fit: BoxFit.scaleDown, child: saveOnlyLabel),
            ),
          )
        : FilledButton(
            onPressed: _saving ? null : () => _save(s, logToday: false),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: FittedBox(fit: BoxFit.scaleDown, child: saveOnlyLabel),
            ),
          );

    final Widget saveAndLogBtn = widget.logAfterSave
        ? FilledButton(
            onPressed: _saving ? null : () => _save(s, logToday: true),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: FittedBox(fit: BoxFit.scaleDown, child: saveAndLogLabel),
            ),
          )
        : OutlinedButton(
            onPressed: _saving ? null : () => _save(s, logToday: true),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: FittedBox(fit: BoxFit.scaleDown, child: saveAndLogLabel),
            ),
          );

    final ordered = widget.logAfterSave ? [saveOnlyBtn, saveAndLogBtn] : [saveAndLogBtn, saveOnlyBtn];

    return LayoutBuilder(builder: (_, c) {
      if (c.maxWidth < 340) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ordered[1],
            const SizedBox(height: 10),
            ordered[0],
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: ordered[0]),
          const SizedBox(width: 10),
          Expanded(child: ordered[1]),
        ],
      );
    });
  }

  Widget _numField(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final rawSearch = FoodSearch(s.rawFoods);
    final q = _search.text.trim();
    final matches = q.isEmpty ? const <FoodMatch>[] : rawSearch.search(q, limit: 8, preferPrepared: false);
    final preview = _parts.isEmpty ? null : _computePerServing(s);
    final tt = Theme.of(context).textTheme;

    return AarogyaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Add Dish / Recipe')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: 'lookup',
                icon: Icon(Icons.travel_explore),
                label: FittedBox(fit: BoxFit.scaleDown, child: Text('By Dish Name', maxLines: 1)),
              ),
              ButtonSegment(
                value: 'recipe',
                icon: Icon(Icons.soup_kitchen),
                label: FittedBox(fit: BoxFit.scaleDown, child: Text('From Recipe', maxLines: 1)),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (v) => setState(() => _mode = v.first),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Dish name (e.g. Homemade Kadhai Paneer)'),
          ),
          const SizedBox(height: 10),

          if (_mode == 'lookup') ...[
            TextField(
              controller: _unit,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Serving unit (bowl, plate, piece)'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _aiBusy ? null : () => _fetchByDishName(s),
              icon: _aiBusy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              label: Text(_lookedUpBase == null ? 'Fetch Nutrition' : 'Re-fetch Nutrition'),
            ),
            if (_lookedUpBase != null) ...[
              const SizedBox(height: 14),
              Text('Review & edit if needed (per 1 ${_unit.text.trim().isEmpty ? 'serving' : _unit.text.trim()})',
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              LayoutBuilder(builder: (_, c) {
                final cols = c.maxWidth >= 460 ? 3 : 2;
                final w = (c.maxWidth - (cols - 1) * 10) / cols;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(width: w, child: _numField(_kcal, 'Calories (kcal)')),
                    SizedBox(width: w, child: _numField(_protein, 'Protein (g)')),
                    SizedBox(width: w, child: _numField(_carbs, 'Carbs (g)')),
                    SizedBox(width: w, child: _numField(_fat, 'Fat (g)')),
                    SizedBox(width: w, child: _numField(_sugar, 'Sugar (g)')),
                    SizedBox(width: w, child: _numField(_fiber, 'Fiber (g)')),
                    SizedBox(width: w, child: _numField(_satFat, 'Sat Fat (g)')),
                    SizedBox(width: w, child: _numField(_sodium, 'Sodium (mg)')),
                    SizedBox(width: w, child: _numField(_chol, 'Cholesterol (mg)')),
                  ],
                );
              }),
              const SizedBox(height: 18),
              _buildSaveButtons(s),
            ],
          ] else ...[
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _servings,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Servings made'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _unit,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Serving unit (bowl, plate)'),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            const SectionTitle('Describe your recipe (AI)'),
            TextField(
              controller: _nlRecipe,
              minLines: 3,
              maxLines: 5,
              enabled: !_aiBusy,
              decoration: const InputDecoration(
                hintText: 'e.g. 200g paneer, 2 tomatoes, 1 onion, 1 tbsp ghee,\nspices — makes 2 bowls',
                hintMaxLines: 3,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _aiBusy ? null : () => _parseNlRecipe(s),
              icon: _aiBusy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              label: const Text('Extract Ingredients from Recipe'),
            ),
            const SizedBox(height: 14),
            const SectionTitle('Or add raw ingredients manually'),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search raw ingredients (paneer, tomato, oil, onion...)',
              ),
            ),
            if (matches.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final m in matches)
                ListTile(
                  dense: true,
                  title: Text(m.food.name),
                  subtitle: Text('${m.food.kcal.round()} kcal / 100 g · P ${m.food.protein}g'),
                  trailing: const Icon(Icons.add),
                  onTap: () => _addIngredient(m.food),
                ),
            ],
            if (_parts.isNotEmpty) ...[
              const SizedBox(height: 12),
              const SectionTitle('Ingredients in recipe'),
              for (var i = 0; i < _parts.length; i++)
                ListTile(
                  dense: true,
                  title: Text('${_parts[i].rawFood.name}${_parts[i].estimated ? ' (est.)' : ''}'),
                  subtitle: Text('${fmtNum(_parts[i].grams, 0)} g'),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() => _parts.removeAt(i)),
                  ),
                ),
            ],
            if (preview != null) ...[
              const SizedBox(height: 12),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Per 1 ${preview.unit}', style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text('${preview.kcal.round()} kcal  |  Protein ${preview.protein} g  |  Carbs ${preview.carbs} g  |  Fat ${preview.fat} g'),
                    Text(
                      'Sugar ${preview.sugar} g  ·  Fiber ${preview.fiber} g  ·  SatFat ${preview.satFat} g  ·  Sodium ${preview.sodium.round()} mg  ·  Chol ${preview.cholesterol.round()} mg',
                      style: tt.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            _buildSaveButtons(s),
          ],
        ],
      ),
      ),
    );
  }
}

// ------------------------------------------------------------ Manual Editor
class _EditDishSheet extends StatefulWidget {
  final FoodItem? existing;
  const _EditDishSheet({this.existing});

  @override
  State<_EditDishSheet> createState() => _EditDishSheetState();
}

class _EditDishSheetState extends State<_EditDishSheet> {
  final _name = TextEditingController();
  final _unit = TextEditingController(text: 'serving');
  final _kcal = TextEditingController();
  final _protein = TextEditingController(text: '0');
  final _carbs = TextEditingController(text: '0');
  final _fat = TextEditingController(text: '0');
  final _sugar = TextEditingController(text: '0');
  final _fiber = TextEditingController(text: '0');
  final _satFat = TextEditingController(text: '0');
  final _sodium = TextEditingController(text: '0');
  final _chol = TextEditingController(text: '0');
  String _qualityTag = 'whole';

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _name.text = e.name;
      _unit.text = e.unit;
      _kcal.text = fmtNum(e.kcal, 0);
      _protein.text = fmtNum(e.protein, 1);
      _carbs.text = fmtNum(e.carbs, 1);
      _fat.text = fmtNum(e.fat, 1);
      _sugar.text = fmtNum(e.sugar, 1);
      _fiber.text = fmtNum(e.fiber, 1);
      _satFat.text = fmtNum(e.satFat, 1);
      _sodium.text = fmtNum(e.sodium, 0);
      _chol.text = fmtNum(e.cholesterol, 0);
      if (e.tags.any(FoodQuality.badTags.contains)) {
        _qualityTag = e.tags.firstWhere(FoodQuality.badTags.contains);
      } else if (e.tags.any(FoodQuality.goodTags.contains)) {
        _qualityTag = 'whole';
      } else {
        _qualityTag = 'ok';
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _unit, _kcal, _protein, _carbs, _fat, _sugar, _fiber, _satFat, _sodium, _chol]) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  void _save() {
    final name = _name.text.trim();
    final kcal = double.tryParse(_kcal.text.trim());
    if (name.isEmpty || kcal == null || kcal < 0) return;

    final tags = <String>[
      if (_qualityTag != 'ok') _qualityTag,
    ];
    final ex = widget.existing;
    Navigator.pop(
      context,
      FoodItem(
        id: ex?.id ?? 'cu_${newId()}',
        sourceType: 'custom',
        category: ex?.category ?? 'sabji',
        name: name,
        unit: _unit.text.trim().isEmpty ? 'serving' : _unit.text.trim(),
        kcal: kcal,
        protein: _num(_protein),
        carbs: _num(_carbs),
        fat: _num(_fat),
        satFat: _num(_satFat),
        sugar: _num(_sugar),
        fiber: _num(_fiber),
        sodium: _num(_sodium),
        cholesterol: _num(_chol),
        iron: ex?.iron ?? 0,
        zinc: ex?.zinc ?? 0,
        tags: tags,
        veg: ex?.veg ?? true,
        custom: true,
      ),
    );
  }

  Widget _field(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
      child: ListView(
        shrinkWrap: true,
        children: [
          Text(
            widget.existing == null ? 'Add Custom Dish' : 'Edit Custom Dish',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Dish name')),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: _unit, decoration: const InputDecoration(labelText: 'Serving unit'))),
            const SizedBox(width: 10),
            Expanded(child: _field(_kcal, 'Calories (kcal)')),
          ]),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (_, c) {
            final cols = c.maxWidth >= 460 ? 3 : 2;
            final w = (c.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(width: w, child: _field(_protein, 'Protein (g)')),
                SizedBox(width: w, child: _field(_carbs, 'Carbs (g)')),
                SizedBox(width: w, child: _field(_fat, 'Fat (g)')),
                SizedBox(width: w, child: _field(_sugar, 'Sugar (g)')),
                SizedBox(width: w, child: _field(_fiber, 'Fiber (g)')),
                SizedBox(width: w, child: _field(_satFat, 'Sat Fat (g)')),
                SizedBox(width: w, child: _field(_sodium, 'Sodium (mg)')),
                SizedBox(width: w, child: _field(_chol, 'Cholesterol (mg)')),
              ],
            );
          }),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: 'whole',
                label: FittedBox(fit: BoxFit.scaleDown, child: Text('Good', maxLines: 1)),
              ),
              ButtonSegment(
                value: 'ok',
                label: FittedBox(fit: BoxFit.scaleDown, child: Text('Okay', maxLines: 1)),
              ),
              ButtonSegment(
                value: 'junk',
                label: FittedBox(fit: BoxFit.scaleDown, child: Text('Bad', maxLines: 1)),
              ),
            ],
            selected: {_qualityTag == 'whole' || _qualityTag == 'ok' ? _qualityTag : 'junk'},
            onSelectionChanged: (v) => setState(() => _qualityTag = v.first),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _save,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Save Dish'),
            ),
          ),
        ],
      ),
    );
  }
}
