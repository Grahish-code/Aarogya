class UserProfile {
  final String name;
  final int age;
  final String sex; // male | female
  final double heightCm;
  final double weightKg;
  final double targetWeightKg;
  final String activity; // sedentary | light | moderate | active
  final String goal; // lose | maintain | gain
  final double weeklyRateKg;
  final bool vegetarian;
  final String why; // "why I started" in the user's own words
  final String weakMoments; // when the user usually slips
  final String scheduleSummary; // AI-summarized daily routine
  final double? estimatedMaintenanceKcal; // AI/schedule-derived maintenance kcal
  final String healthIssuesSummary; // AI-analyzed health issues summary
  final List<String> healthConditions; // structured tags e.g. ["diabetes", "bp"]
  final double? sugarMaxG; // daily added/total sugar cap in grams
  final String planRationale; // scientific rationale for the plan
  final String? targetDateIso; // optional target date ISO-8601 string
  final String? goalSetDateIso; // date when current goal was set ISO-8601 string
  final String? dobIso; // optional date of birth ISO-8601 string for auto-age

  const UserProfile({
    required this.name,
    required this.age,
    required this.sex,
    required this.heightCm,
    required this.weightKg,
    required this.targetWeightKg,
    required this.activity,
    required this.goal,
    required this.weeklyRateKg,
    required this.vegetarian,
    required this.why,
    required this.weakMoments,
    this.scheduleSummary = '',
    this.estimatedMaintenanceKcal,
    this.healthIssuesSummary = '',
    this.healthConditions = const [],
    this.sugarMaxG,
    this.planRationale = '',
    this.targetDateIso,
    this.goalSetDateIso,
    this.dobIso,
  });

  bool get isMale => sex == 'male';

  /// Planned change in kg over 30 days.
  double get monthlyChangeKg => weeklyRateKg * 30 / 7;

  UserProfile copyWith({
    String? name,
    int? age,
    String? sex,
    double? heightCm,
    double? weightKg,
    double? targetWeightKg,
    String? activity,
    String? goal,
    double? weeklyRateKg,
    bool? vegetarian,
    String? why,
    String? weakMoments,
    String? scheduleSummary,
    double? estimatedMaintenanceKcal,
    String? healthIssuesSummary,
    List<String>? healthConditions,
    double? sugarMaxG,
    String? planRationale,
    String? targetDateIso,
    String? goalSetDateIso,
    String? dobIso,
  }) =>
      UserProfile(
        name: name ?? this.name,
        age: age ?? this.age,
        sex: sex ?? this.sex,
        heightCm: heightCm ?? this.heightCm,
        weightKg: weightKg ?? this.weightKg,
        targetWeightKg: targetWeightKg ?? this.targetWeightKg,
        activity: activity ?? this.activity,
        goal: goal ?? this.goal,
        weeklyRateKg: weeklyRateKg ?? this.weeklyRateKg,
        vegetarian: vegetarian ?? this.vegetarian,
        why: why ?? this.why,
        weakMoments: weakMoments ?? this.weakMoments,
        scheduleSummary: scheduleSummary ?? this.scheduleSummary,
        estimatedMaintenanceKcal: estimatedMaintenanceKcal ?? this.estimatedMaintenanceKcal,
        healthIssuesSummary: healthIssuesSummary ?? this.healthIssuesSummary,
        healthConditions: healthConditions ?? this.healthConditions,
        sugarMaxG: sugarMaxG ?? this.sugarMaxG,
        planRationale: planRationale ?? this.planRationale,
        targetDateIso: targetDateIso ?? this.targetDateIso,
        goalSetDateIso: goalSetDateIso ?? this.goalSetDateIso,
        dobIso: dobIso ?? this.dobIso,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'age': age,
        'sex': sex,
        'heightCm': heightCm,
        'weightKg': weightKg,
        'targetWeightKg': targetWeightKg,
        'activity': activity,
        'goal': goal,
        'weeklyRateKg': weeklyRateKg,
        'vegetarian': vegetarian,
        'why': why,
        'weakMoments': weakMoments,
        if (scheduleSummary.isNotEmpty) 'scheduleSummary': scheduleSummary,
        if (estimatedMaintenanceKcal != null) 'estimatedMaintenanceKcal': estimatedMaintenanceKcal,
        if (healthIssuesSummary.isNotEmpty) 'healthIssuesSummary': healthIssuesSummary,
        if (healthConditions.isNotEmpty) 'healthConditions': healthConditions,
        if (sugarMaxG != null) 'sugarMaxG': sugarMaxG,
        if (planRationale.isNotEmpty) 'planRationale': planRationale,
        if (targetDateIso != null) 'targetDateIso': targetDateIso,
        if (goalSetDateIso != null) 'goalSetDateIso': goalSetDateIso,
        if (dobIso != null) 'dobIso': dobIso,
      };

  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
        name: (j['name'] ?? '') as String,
        age: (j['age'] as num).toInt(),
        sex: (j['sex'] ?? 'male') as String,
        heightCm: (j['heightCm'] as num).toDouble(),
        weightKg: (j['weightKg'] as num).toDouble(),
        targetWeightKg: (j['targetWeightKg'] as num).toDouble(),
        activity: (j['activity'] ?? 'light') as String,
        goal: (j['goal'] ?? 'lose') as String,
        weeklyRateKg: ((j['weeklyRateKg'] ?? 0.5) as num).toDouble(),
        vegetarian: (j['vegetarian'] ?? false) as bool,
        why: (j['why'] ?? '') as String,
        weakMoments: (j['weakMoments'] ?? '') as String,
        scheduleSummary: (j['scheduleSummary'] ?? '') as String,
        estimatedMaintenanceKcal: (j['estimatedMaintenanceKcal'] as num?)?.toDouble(),
        healthIssuesSummary: (j['healthIssuesSummary'] ?? '') as String,
        healthConditions: (j['healthConditions'] is List)
            ? (j['healthConditions'] as List).map((e) => e.toString()).toList()
            : const [],
        sugarMaxG: (j['sugarMaxG'] as num?)?.toDouble(),
        planRationale: (j['planRationale'] ?? '') as String,
        targetDateIso: j['targetDateIso'] as String?,
        goalSetDateIso: j['goalSetDateIso'] as String?,
        dobIso: j['dobIso'] as String?,
      );
}
