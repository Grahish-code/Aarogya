import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/food_modifiers_config.dart';
import '../../core/text_utils.dart';
import '../../logic/food_modifier_calc.dart';
import '../../logic/food_quality.dart';
import '../../models/food_item.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'custom_dishes_screen.dart';

Future<void> showLogFoodSheet(BuildContext context, {String? initialMeal}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _LogFoodSheet(initialMeal: initialMeal),
  );
}

String _mealNow() {
  final n = DateTime.now();
  final m = n.hour * 60 + n.minute;
  if (m >= 6 * 60 && m <= 11 * 60) return 'breakfast';
  if (m > 11 * 60 && m <= 15 * 60) return 'lunch';
  if (m > 15 * 60 && m <= 19 * 60) return 'snack';
  if (m > 19 * 60 && m <= 23 * 60) return 'dinner';
  return 'snack';
}

class _LogFoodSheet extends StatefulWidget {
  final String? initialMeal;
  const _LogFoodSheet({this.initialMeal});

  @override
  State<_LogFoodSheet> createState() => _LogFoodSheetState();
}

class _LogFoodSheetState extends State<_LogFoodSheet> {
  final _q = TextEditingController();
  FoodItem? _sel;
  double _qty = 1;
  FoodModifiers _mods = const FoodModifiers();
  late String _meal;
  String _sourceFilter = 'all'; // all | cooked | raw | packaged | custom
  bool _saving = false;
  Timer? _searchDebounce;
  String _cachedQuery = '';
  String _cachedFilter = 'all';
  List<FoodMatch2> _cachedResults = const [];
  List<FoodItem>? _cachedFrequent;

  void _selectFood(AppState s, FoodItem f) {
    final def = s.defaultModifiersFor(f.id) ?? const FoodModifiers();
    var initQty = 1.0;
    var normalized = def;
    if (def.customGrams != null && (f.servingG ?? f.gramsPerUnit ?? 0) > 0) {
      initQty = def.customGrams! / (f.servingG ?? f.gramsPerUnit!);
      normalized = def.copyWith(portionScale: 1.0, customGrams: () => null);
    } else if ((def.portionScale - 1.0).abs() >= 0.01) {
      initQty = def.portionScale;
      normalized = def.copyWith(portionScale: 1.0);
    }
    setState(() {
      _sel = f;
      _qty = initQty;
      _mods = normalized;
    });
  }

  Future<void> _quickLogOneTap(AppState s, FoodItem f) async {
    if (_saving) return;
    setState(() => _saving = true);
    final def = s.defaultModifiersFor(f.id) ?? const FoodModifiers();
    await s.addFoodDirect(f, 1, _meal, modifiers: def);
    if (mounted) Navigator.pop(context);
  }

  @override
  void initState() {
    super.initState();
    _meal = widget.initialMeal ?? _mealNow();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onQueryChanged(AppState s, String value) {
    _searchDebounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _sel = null;
        _cachedQuery = '';
        _cachedResults = const [];
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 90), () {
      if (!mounted) return;
      _runSearch(s, trimmed, _sourceFilter);
      setState(() => _sel = null);
    });
  }

  void _runSearch(AppState s, String q, String filter) {
    if (q.isEmpty) {
      _cachedQuery = '';
      _cachedFilter = filter;
      _cachedResults = const [];
      return;
    }
    final raw = s.foodSearch
        .search(q, limit: 14, sourceType: filter == 'all' ? null : filter)
        .map((m) => FoodMatch2(m.food))
        .toList();
    _cachedQuery = q;
    _cachedFilter = filter;
    _cachedResults = raw;
  }

  Future<void> _add(AppState s) async {
    final f = _sel;
    if (f == null || _saving) return;
    setState(() => _saving = true);
    await s.addFoodDirect(f, _qty, _meal, modifiers: _mods);
    if (mounted) Navigator.pop(context);
  }

  /// Top 6 most frequently logged foods (last 30 days) for 1-tap re-logging.
  List<FoodItem> _frequentFoods(AppState s) {
    if (_cachedFrequent != null) return _cachedFrequent!;
    final freq = s.foodSearch.frequency;
    if (freq.isEmpty) return _cachedFrequent = const [];
    final byId = {for (final f in s.foodSearch.foods) f.id: f};
    final sortedIds = freq.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final out = <FoodItem>[];
    final seen = <String>{};
    for (final e in sortedIds) {
      final f = byId[e.key];
      if (f != null && seen.add(f.id)) {
        out.add(f);
        if (out.length >= 6) break;
      }
    }
    return _cachedFrequent = out;
  }

  List<FoodMatch2> _search(AppState s, String q) {
    if (_cachedQuery != q || _cachedFilter != _sourceFilter) {
      _runSearch(s, q, _sourceFilter);
    }
    return _cachedResults;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final query = _q.text.trim();
    final results = query.isEmpty ? <FoodMatch2>[] : _search(s, query);
    final frequent = query.isEmpty ? _frequentFoods(s) : const <FoodItem>[];
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    const sourceTabs = [
      ('all', 'All'),
      ('cooked', 'Homemade'),
      ('raw', 'Raw'),
      ('packaged', 'Packaged'),
      ('custom', 'My Dishes'),
    ];

    final maxH = MediaQuery.of(context).size.height * 0.90;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          if (_sel == null) ...[
            Row(
              children: [
                Expanded(
                  child: Text('Log Food',
                      style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                ),
                Text(
                  '${s.foodSearch.foods.length} items',
                  style: tt.labelMedium?.copyWith(color: Theme.of(context).hintColor),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _q,
              autofocus: false,
              onChanged: (v) => _onQueryChanged(s, v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search roti, dal, milk, paneer, kurkure...',
                suffixIcon: _q.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchDebounce?.cancel();
                          setState(() {
                            _q.clear();
                            _sel = null;
                            _cachedQuery = '';
                            _cachedResults = const [];
                          });
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in sourceTabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(tab.$2),
                        selected: _sourceFilter == tab.$1,
                        onSelected: (_) => setState(() => _sourceFilter = tab.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (query.isEmpty) ...[
              if (frequent.isNotEmpty) ...[
                Text('QUICK ADD FROM YOUR FREQUENT ITEMS',
                    style: tt.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                      color: Theme.of(context).hintColor,
                    )),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final f in frequent.where(
                              (x) => _sourceFilter == 'all' || x.sourceType == _sourceFilter))
                            ActionChip(
                              avatar: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Mq.quality(FoodQuality.classify(f)),
                                ),
                              ),
                              label: Text(f.name),
                              onPressed: () => _selectFood(s, f),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: Center(
                    child: Text(
                      'Type any dish, ingredient, or packaged snack above.',
                      style: tt.bodyMedium?.copyWith(color: Theme.of(context).hintColor),
                    ),
                  ),
                ),
            ] else
              Flexible(
                child: results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            'No match for "$query". Try All or build a custom recipe below.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Theme.of(context).hintColor),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: results.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final r = results[i];
                          final qColor = Mq.quality(FoodQuality.classify(r.food));
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _selectFood(s, r.food),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              decoration: BoxDecoration(
                                color: Mq.glassSurface(context, darkAlpha: 12, lightAlpha: 220),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Mq.glassSubtleBorder(context)),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: qColor,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(r.food.name,
                                            style: const TextStyle(fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 2),
                                        Text(
                                          'per ${r.food.unit} · P ${fmtNum(r.food.protein, 1)}g · C ${fmtNum(r.food.carbs, 1)}g',
                                          style: tt.bodySmall
                                              ?.copyWith(color: Theme.of(context).hintColor),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text('${r.food.kcal.round()} kcal',
                                      style: const TextStyle(fontWeight: FontWeight.w800)),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    tooltip: '1-tap log',
                                    icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _saving ? null : () => _quickLogOneTap(s, r.food),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            const SizedBox(height: 8),
            LayoutBuilder(builder: (context, c) {
              final buildBtn = OutlinedButton.icon(
                icon: const Icon(Icons.soup_kitchen_outlined, size: 17),
                label: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Build Recipe', maxLines: 1),
                ),
                onPressed: () async {
                  final nav = Navigator.of(context);
                  final messenger = ScaffoldMessenger.of(context);
                  final res = await nav.push<RecipeSaveResult>(
                    MaterialPageRoute(
                      builder: (_) => RecipeBuilderScreen(
                        logAfterSave: true,
                        initialMeal: _meal,
                      ),
                    ),
                  );
                  if (res == null || !mounted) return;
                  if (res.logged) {
                    nav.pop();
                  } else {
                    setState(() {
                      _q.text = res.dish.name;
                      _sourceFilter = 'custom';
                      _sel = null;
                    });
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text('Saved "${res.dish.name}" to My Dishes (not logged today).'),
                      ),
                    );
                  }
                },
              );
              final customBtn = OutlinedButton.icon(
                icon: const Icon(Icons.restaurant_menu_rounded, size: 17),
                label: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Custom Dishes', maxLines: 1),
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CustomDishesScreen()),
                ),
              );
              if (c.maxWidth < 280) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [buildBtn, const SizedBox(height: 8), customBtn],
                );
              }
              return Row(
                children: [
                  Expanded(child: buildBtn),
                  const SizedBox(width: 8),
                  Expanded(child: customBtn),
                ],
              );
            }),
          ] else
            Flexible(
              child: Builder(builder: (context) {
                final f = _sel!;
                final calc = FoodModifierCalc.calculate(
                  food: f,
                  servings: _qty,
                  modifiers: _mods,
                  gheeRow: s.gheeFood,
                );
                final hasDefault = s.hasSavedDefaultFor(f.id);
                final stdSugarTsp = f.hasAddedSugarData
                    ? (f.addedSugarPerServing! / FoodModifiersConfig.sugarGramsPerTsp)
                    : 0.0;
                final activeSugarTsp = _mods.sugarTsp ?? stdSugarTsp;
                final showSugar = FoodModifiersConfig.supportsSugar(f.group, f.name);
                final showGhee = FoodModifiersConfig.supportsGhee(f.group, f.name);
                final showOil = FoodModifiersConfig.supportsOilLevel(f.group, f.name);
                final showSalt = FoodModifiersConfig.supportsSalt(f.group);
                final showWhere = f.askHomeOrOutside;

                String fmtShort(double? v, String unit) =>
                    v == null ? 'N/A' : '${fmtNum(v, 1)}$unit';

                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Back to search',
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () => setState(() => _sel = null),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(f.name,
                                    style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                                Text('Base: 1 ${f.unit} (${f.kcal.round()} kcal)',
                                    style: tt.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Pill(FoodQuality.label(FoodQuality.classify(f)),
                              Mq.quality(FoodQuality.classify(f))),
                        ],
                      ),
                      if (hasDefault) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: cs.primary.withAlpha(24),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cs.primary.withAlpha(70)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.auto_awesome_rounded, size: 15, color: cs.primary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'My ${f.name} default applied',
                                  style: tt.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                onPressed: () async {
                                  await s.resetDefaultModifiers(f.id);
                                  if (mounted) {
                                    setState(() => _mods = const FoodModifiers());
                                  }
                                },
                                child: const Text('Reset'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text('PORTION SIZE',
                          style: tt.labelSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: Theme.of(context).hintColor,
                          )),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final mult in const [0.5, 1.0, 1.5, 2.0, 3.0])
                            ChoiceChip(
                              label: Text('${fmtNum(mult, 1)}x'),
                              selected: (_qty - mult).abs() < 0.01,
                              onSelected: (_) => setState(() {
                                _qty = mult;
                                _mods = _mods.copyWith(
                                  portionScale: 1.0,
                                  customGrams: () => null,
                                );
                              }),
                            ),
                          ActionChip(
                            avatar: const Icon(Icons.edit_outlined, size: 15),
                            label: Text((_qty != 0.5 &&
                                    _qty != 1.0 &&
                                    _qty != 1.5 &&
                                    _qty != 2.0 &&
                                    _qty != 3.0)
                                ? '${fmtNum(_qty, 2)}x'
                                : 'Custom'),
                            onPressed: () async {
                              final c = TextEditingController(text: fmtNum(_qty, 2));
                              final v = await showDialog<double>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Custom portion'),
                                  content: TextField(
                                    controller: c,
                                    autofocus: true,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(decimal: true),
                                    decoration: InputDecoration(
                                      labelText: 'Portion multiplier (e.g. 0.5 or 2.5)',
                                      suffixText: f.unit,
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Cancel')),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, double.tryParse(c.text.trim())),
                                      child: const Text('Set'),
                                    ),
                                  ],
                                ),
                              );
                              if (v != null && v > 0 && v <= 50) {
                                setState(() {
                                  _qty = v;
                                  _mods = _mods.copyWith(
                                    portionScale: 1.0,
                                    customGrams: () => null,
                                  );
                                });
                              }
                            },
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.scale_outlined, size: 15),
                            label: Text(
                              '${((f.servingG ?? f.gramsPerUnit ?? 100.0) * _qty).round()} g',
                            ),
                            onPressed: () async {
                              final baseG = f.servingG ?? f.gramsPerUnit ?? 100.0;
                              final c = TextEditingController(text: '${(baseG * _qty).round()}');
                              final v = await showDialog<double>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Custom grams'),
                                  content: TextField(
                                    controller: c,
                                    autofocus: true,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(decimal: true),
                                    decoration: const InputDecoration(
                                      labelText: 'Weight in grams',
                                      suffixText: 'g',
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Cancel')),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, double.tryParse(c.text.trim())),
                                      child: const Text('Set'),
                                    ),
                                  ],
                                ),
                              );
                              if (v != null && v > 0 && v <= 5000 && baseG > 0) {
                                setState(() {
                                  _qty = v / baseG;
                                  _mods = _mods.copyWith(
                                    portionScale: 1.0,
                                    customGrams: () => null,
                                  );
                                });
                              }
                            },
                          ),
                        ],
                      ),
                      if (showSugar) ...[
                        const SizedBox(height: 12),
                        Text(
                          f.hasAddedSugarData ? 'SUGAR (TSP)' : 'ADD SUGAR (BASE UNKNOWN)',
                          style: tt.labelSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: Theme.of(context).hintColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final tsp in FoodModifiersConfig.sugarTspPresets)
                              if (f.hasAddedSugarData || tsp >= 0)
                                ChoiceChip(
                                  label: Text(
                                    f.hasAddedSugarData
                                        ? '${fmtNum(tsp, 0)} tsp'
                                        : (tsp == 0 ? 'None' : '+${fmtNum(tsp, 0)} tsp'),
                                  ),
                                  selected: (_mods.sugarTsp == null &&
                                          (activeSugarTsp - tsp).abs() < 0.25) ||
                                      (_mods.sugarTsp != null && (_mods.sugarTsp! - tsp).abs() < 0.01),
                                  onSelected: (_) => setState(() {
                                    _mods = _mods.copyWith(sugarTsp: () => tsp);
                                  }),
                                ),
                            ActionChip(
                              avatar: const Icon(Icons.edit_outlined, size: 15),
                              label: const Text('Custom'),
                              onPressed: () async {
                                final c = TextEditingController(
                                    text: fmtNum(_mods.sugarTsp ?? stdSugarTsp, 1));
                                final v = await showDialog<double>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(f.hasAddedSugarData ? 'Sugar (tsp)' : 'Add sugar (tsp)'),
                                    content: TextField(
                                      controller: c,
                                      autofocus: true,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Teaspoons (1 tsp = 4 g)',
                                        suffixText: 'tsp',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('Cancel')),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, double.tryParse(c.text.trim())),
                                        child: const Text('Set'),
                                      ),
                                    ],
                                  ),
                                );
                                if (v != null && v >= 0 && v <= 20) {
                                  setState(() => _mods = _mods.copyWith(sugarTsp: () => v));
                                }
                              },
                            ),
                          ],
                        ),
                      ],
                      if (showGhee) ...[
                        const SizedBox(height: 12),
                        Text('GHEE / BUTTER ON TOP',
                            style: tt.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: Theme.of(context).hintColor,
                            )),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final g in FoodModifiersConfig.gheeTspPresets)
                              ChoiceChip(
                                label: Text(g == 0 ? 'None' : '${fmtNum(g, 1)} tsp'),
                                selected: (_mods.gheeTsp - g).abs() < 0.01,
                                onSelected: (_) =>
                                    setState(() => _mods = _mods.copyWith(gheeTsp: g)),
                              ),
                          ],
                        ),
                      ],
                      if (showOil) ...[
                        const SizedBox(height: 12),
                        Text('OIL LEVEL',
                            style: tt.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: Theme.of(context).hintColor,
                            )),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final o in const [
                              ('less', 'Less (-1 tsp)'),
                              ('normal', 'Normal'),
                              ('extra', 'Extra (+1 tsp)'),
                            ])
                              ChoiceChip(
                                label: Text(o.$2),
                                selected: _mods.oilLevel == o.$1,
                                onSelected: (_) =>
                                    setState(() => _mods = _mods.copyWith(oilLevel: o.$1)),
                              ),
                          ],
                        ),
                      ],
                      if (showSalt) ...[
                        const SizedBox(height: 12),
                        Text('SALT',
                            style: tt.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: Theme.of(context).hintColor,
                            )),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final sl in const [
                              ('less', 'Less'),
                              ('normal', 'Normal'),
                              ('extra', 'Extra'),
                            ])
                              ChoiceChip(
                                label: Text(sl.$2),
                                selected: _mods.saltLevel == sl.$1,
                                onSelected: (_) =>
                                    setState(() => _mods = _mods.copyWith(saltLevel: sl.$1)),
                              ),
                          ],
                        ),
                      ],
                      if (showWhere) ...[
                        const SizedBox(height: 12),
                        Text('WHERE EATEN',
                            style: tt.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: Theme.of(context).hintColor,
                            )),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final w in const [
                              ('home', 'Home'),
                              ('canteen', 'Canteen'),
                              ('restaurant', 'Restaurant'),
                            ])
                              ChoiceChip(
                                label: Text(w.$2),
                                selected: _mods.whereEaten == w.$1,
                                onSelected: (_) =>
                                    setState(() => _mods = _mods.copyWith(whereEaten: w.$1)),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      // Live scaled nutrition preview strip (unknown -> not available / N/A)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest.withAlpha(140),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Mq.glassSubtleBorder(context)),
                        ),
                        child: Row(
                          children: [
                            _MacroPreview('Calories', '${calc.kcal.round()}'),
                            _MacroPreview('Protein', fmtShort(calc.protein, 'g')),
                            _MacroPreview('Carbs', fmtShort(calc.carbs, 'g')),
                            _MacroPreview('Fat', fmtShort(calc.fat, 'g')),
                            _MacroPreview('Added Sugar', fmtShort(calc.addedSugar, 'g')),
                          ],
                        ),
                      ),
                      if (calc.addedSugar == null || calc.protein == null || calc.fat == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'N/A = nutrient data not available in database (never counted as 0).',
                            style: tt.labelSmall?.copyWith(color: Theme.of(context).hintColor),
                          ),
                        ),
                      const SizedBox(height: 14),
                      Text('MEAL SLOT',
                          style: tt.labelSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: Theme.of(context).hintColor,
                          )),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final m in const [
                            ('breakfast', 'Breakfast'),
                            ('lunch', 'Lunch'),
                            ('snack', 'Snack'),
                            ('dinner', 'Dinner'),
                          ])
                            ChoiceChip(
                              label: Text(m.$2),
                              selected: _meal == m.$1,
                              onSelected: (_) => setState(() => _meal = m.$1),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SafeArea(
                        top: false,
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _saving ? null : () => _add(s),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                'Log ${fmtNum(_qty, 2)}x ${f.name} · ${calc.kcal.round()} kcal',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
        ],
      ),
      ),
    );
  }
}

class _MacroPreview extends StatelessWidget {
  final String label;
  final String value;
  const _MacroPreview(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Expanded(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            children: [
              Text(value, style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
              const SizedBox(height: 2),
              Text(label, style: tt.labelSmall?.copyWith(color: Theme.of(context).hintColor)),
            ],
          ),
        ),
      ),
    );
  }
}

class FoodMatch2 {
  final FoodItem food;
  const FoodMatch2(this.food);
}
