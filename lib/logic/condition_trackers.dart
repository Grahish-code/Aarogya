import '../models/user_profile.dart';
import 'day_scorer.dart';
import 'nutrition_calc.dart';

class ConditionMeter {
  final String id; // e.g. "hair_health:iron"
  final String condition; // e.g. "Hair Health"
  final String label; // e.g. "Iron"
  final double current;
  final double target;
  final String unit;
  final bool isUpperLimit; // true = stay below target; false = aim to reach target

  const ConditionMeter({
    required this.id,
    required this.condition,
    required this.label,
    required this.current,
    required this.target,
    required this.unit,
    required this.isUpperLimit,
  });

  double get fraction => target <= 0 ? 0.0 : (current / target).clamp(0.0, 1.0).toDouble();
  bool get exceeded => isUpperLimit && current > target;
  bool get nearLimit => isUpperLimit && !exceeded && fraction >= 0.85;
}

class TrackerOption {
  final String id; // "<groupId>:<nutrientKey>"
  final String label;
  final String unit;
  final bool isUpperLimit;
  const TrackerOption({
    required this.id,
    required this.label,
    required this.unit,
    required this.isUpperLimit,
  });
}

class TrackerGroup {
  final String id;
  final String title;
  final String subtitle;
  final List<TrackerOption> options;
  const TrackerGroup({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.options,
  });
}

class ConditionGroupSummary {
  final String groupId;
  final String title;
  final List<ConditionMeter> meters;

  const ConditionGroupSummary({
    required this.groupId,
    required this.title,
    required this.meters,
  });

  bool get exceeded => meters.any((m) => m.exceeded);
  bool get nearLimit => !exceeded && meters.any((m) => m.nearLimit);
  bool get hasUpperLimit => meters.any((m) => m.isUpperLimit);

  double get progress {
    if (meters.isEmpty) return 0;
    if (hasUpperLimit) {
      // Show highest risk fraction among upper-limit meters in this group.
      var maxF = 0.0;
      for (final m in meters) {
        if (m.isUpperLimit && m.fraction > maxF) maxF = m.fraction;
      }
      return maxF;
    }
    var sum = 0.0;
    for (final m in meters) {
      sum += m.fraction;
    }
    return (sum / meters.length).clamp(0.0, 1.0);
  }
}

/// Grouped health condition trackers that users can opt into from the dashboard.
class ConditionTrackers {
  static const List<TrackerGroup> groups = [
    TrackerGroup(
      id: 'diabetes',
      title: 'Diabetes',
      subtitle: 'Tracks daily sugar limit and blood-sugar-buffering fiber',
      options: [
        TrackerOption(id: 'diabetes:sugar', label: 'Sugar', unit: 'g', isUpperLimit: true),
        TrackerOption(id: 'diabetes:fiber', label: 'Fiber', unit: 'g', isUpperLimit: false),
      ],
    ),
    TrackerGroup(
      id: 'cholesterol',
      title: 'Cholesterol',
      subtitle: 'Tracks dietary cholesterol, saturated fat, and soluble fiber',
      options: [
        TrackerOption(id: 'cholesterol:cholesterol', label: 'Cholesterol', unit: 'mg', isUpperLimit: true),
        TrackerOption(id: 'cholesterol:sat_fat', label: 'Saturated Fat', unit: 'g', isUpperLimit: true),
        TrackerOption(id: 'cholesterol:fiber', label: 'Fiber', unit: 'g', isUpperLimit: false),
      ],
    ),
    TrackerGroup(
      id: 'bp',
      title: 'Blood Pressure',
      subtitle: 'Tracks daily sodium intake',
      options: [
        TrackerOption(id: 'bp:sodium', label: 'Sodium', unit: 'mg', isUpperLimit: true),
      ],
    ),
    TrackerGroup(
      id: 'hair_health',
      title: 'Hair Health',
      subtitle: 'Tracks iron, zinc, and protein that support hair growth',
      options: [
        TrackerOption(id: 'hair_health:iron', label: 'Iron', unit: 'mg', isUpperLimit: false),
        TrackerOption(id: 'hair_health:zinc', label: 'Zinc', unit: 'mg', isUpperLimit: false),
        TrackerOption(id: 'hair_health:protein', label: 'Protein', unit: 'g', isUpperLimit: false),
      ],
    ),
    TrackerGroup(
      id: 'skin_acne',
      title: 'Skin / Pimples',
      subtitle: 'Tracks sugar spikes and skin-healing zinc',
      options: [
        TrackerOption(id: 'skin_acne:sugar', label: 'Sugar', unit: 'g', isUpperLimit: true),
        TrackerOption(id: 'skin_acne:zinc', label: 'Zinc', unit: 'mg', isUpperLimit: false),
      ],
    ),
    TrackerGroup(
      id: 'fatty_liver',
      title: 'Fatty Liver',
      subtitle: 'Tracks sugar, saturated fat, and protective fiber',
      options: [
        TrackerOption(id: 'fatty_liver:sugar', label: 'Sugar', unit: 'g', isUpperLimit: true),
        TrackerOption(id: 'fatty_liver:sat_fat', label: 'Saturated Fat', unit: 'g', isUpperLimit: true),
        TrackerOption(id: 'fatty_liver:fiber', label: 'Fiber', unit: 'g', isUpperLimit: false),
      ],
    ),
  ];

  static ConditionMeter? _buildMeter(
    TrackerGroup g,
    TrackerOption opt,
    UserProfile p,
    DayTotals totals,
    Targets? targets,
  ) {
    final key = opt.id.split(':').last;
    switch (key) {
      case 'sugar':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.sugar,
          target: g.id == 'diabetes' ? (targets?.sugarMax ?? 25) : 25,
          unit: opt.unit,
          isUpperLimit: true,
        );
      case 'fiber':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.fiber,
          target: 28,
          unit: opt.unit,
          isUpperLimit: false,
        );
      case 'cholesterol':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.cholesterol,
          target: 300,
          unit: opt.unit,
          isUpperLimit: true,
        );
      case 'sat_fat':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.satFat,
          target: g.id == 'fatty_liver' ? 18 : 20,
          unit: opt.unit,
          isUpperLimit: true,
        );
      case 'sodium':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.sodium,
          target: 2000,
          unit: opt.unit,
          isUpperLimit: true,
        );
      case 'iron':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.iron,
          target: p.isMale ? 10 : 18,
          unit: opt.unit,
          isUpperLimit: false,
        );
      case 'zinc':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.zinc,
          target: p.isMale ? 11 : 8,
          unit: opt.unit,
          isUpperLimit: false,
        );
      case 'protein':
        return ConditionMeter(
          id: opt.id,
          condition: g.title,
          label: opt.label,
          current: totals.protein,
          target: targets?.protein ?? 65,
          unit: opt.unit,
          isUpperLimit: false,
        );
      default:
        return null;
    }
  }

  /// Grouped summaries for only the tracker IDs the user explicitly selected.
  static List<ConditionGroupSummary> selectedGroups(
    Set<String> selectedIds,
    UserProfile p,
    DayTotals totals,
    Targets? targets,
  ) {
    if (selectedIds.isEmpty) return const [];
    final out = <ConditionGroupSummary>[];
    for (final g in groups) {
      final meters = <ConditionMeter>[];
      for (final opt in g.options) {
        if (selectedIds.contains(opt.id)) {
          final m = _buildMeter(g, opt, p, totals, targets);
          if (m != null) meters.add(m);
        }
      }
      if (meters.isNotEmpty) {
        out.add(ConditionGroupSummary(groupId: g.id, title: g.title, meters: meters));
      }
    }
    return out;
  }

  /// Flat list of active meters (deduplicated by condition+label) for RulesEngine & Coach FACTS.
  static List<ConditionMeter> flatMeters(
    Set<String> selectedIds,
    UserProfile p,
    DayTotals totals,
    Targets? targets,
  ) =>
      selectedGroups(selectedIds, p, totals, targets).expand((g) => g.meters).toList();
}
