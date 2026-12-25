import '../core/dates.dart';
import '../core/text_utils.dart';

/// "I will not eat X for N days." All counting is done here in code.
class Promise {
  final String id;
  final String food;
  final List<String> aliases;
  final List<String> tags; // also block any food carrying one of these tags
  final DateTime startDate;
  final int durationDays;
  final String reason;
  final String breakRule; // keepDeadline | resetTimer
  final String status; // active | completed | abandoned
  final List<DateTime> breaks;
  final List<DateTime> resists;

  const Promise({
    required this.id,
    required this.food,
    this.aliases = const [],
    this.tags = const [],
    required this.startDate,
    required this.durationDays,
    this.reason = '',
    this.breakRule = 'keepDeadline',
    this.status = 'active',
    this.breaks = const [],
    this.resists = const [],
  });

  bool get isActive => status == 'active';
  int get breakCount => breaks.length;
  int get resistCount => resists.length;
  DateTime? get lastBreak => breaks.isEmpty ? null : breaks.last;
  List<String> get phrases => [food, ...aliases];

  /// With "resetTimer" the clock restarts on the day of the last break.
  DateTime get effectiveStart => (breakRule == 'resetTimer' && breaks.isNotEmpty)
      ? dayStart(breaks.last)
      : dayStart(startDate);

  DateTime get lastDay => addDays(effectiveStart, durationDays - 1);

  bool hasStarted(DateTime now) => daysBetween(effectiveStart, now) >= 0;
  bool isExpired(DateTime now) => daysBetween(lastDay, now) > 0;
  bool isInEffect(DateTime now) => isActive && hasStarted(now) && !isExpired(now);

  /// 1-based day number, 0 if it has not started yet.
  int dayNumber(DateTime now) {
    final n = daysBetween(effectiveStart, now) + 1;
    if (n < 1) return 0;
    return n > durationDays ? durationDays : n;
  }

  /// Days remaining after today.
  int daysLeft(DateTime now) {
    final d = daysBetween(now, lastDay);
    return d < 0 ? 0 : d;
  }

  /// Days since the last break (or since the start if never broken).
  int cleanDays(DateTime now) {
    final from = breaks.isEmpty ? dayStart(startDate) : dayStart(breaks.last);
    final d = daysBetween(from, now);
    return d < 0 ? 0 : d;
  }

  int breaksOn(DateTime day) => breaks.where((b) => sameDay(b, day)).length;

  Promise copyWith({
    String? food,
    List<String>? aliases,
    List<String>? tags,
    DateTime? startDate,
    int? durationDays,
    String? reason,
    String? breakRule,
    String? status,
    List<DateTime>? breaks,
    List<DateTime>? resists,
  }) =>
      Promise(
        id: id,
        food: food ?? this.food,
        aliases: aliases ?? this.aliases,
        tags: tags ?? this.tags,
        startDate: startDate ?? this.startDate,
        durationDays: durationDays ?? this.durationDays,
        reason: reason ?? this.reason,
        breakRule: breakRule ?? this.breakRule,
        status: status ?? this.status,
        breaks: breaks ?? this.breaks,
        resists: resists ?? this.resists,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'food': food,
        'aliases': aliases,
        'tags': tags,
        'startDate': startDate.toIso8601String(),
        'durationDays': durationDays,
        'reason': reason,
        'breakRule': breakRule,
        'status': status,
        'breaks': breaks.map((d) => d.toIso8601String()).toList(),
        'resists': resists.map((d) => d.toIso8601String()).toList(),
      };

  factory Promise.fromJson(Map<String, dynamic> j) => Promise(
        id: j['id'] as String,
        food: j['food'] as String,
        aliases: ((j['aliases'] ?? const []) as List).map((e) => e.toString()).toList(),
        tags: ((j['tags'] ?? const []) as List).map((e) => e.toString()).toList(),
        startDate: DateTime.parse(j['startDate'] as String),
        durationDays: (j['durationDays'] as num).toInt(),
        reason: (j['reason'] ?? '') as String,
        breakRule: (j['breakRule'] ?? 'keepDeadline') as String,
        status: (j['status'] ?? 'active') as String,
        breaks: ((j['breaks'] ?? const []) as List)
            .map((e) => DateTime.parse(e as String))
            .toList(),
        resists: ((j['resists'] ?? const []) as List)
            .map((e) => DateTime.parse(e as String))
            .toList(),
      );
}

/// Decides whether some text / food counts as the thing you promised to avoid.
class PromiseMatcher {
  /// [names] = free text and/or food names + aliases. [tags] = tags of the foods.
  static bool matches(Promise p, List<String> names, Set<String> tags) {
    for (final n in names) {
      for (final phrase in p.phrases) {
        if (containsPhraseFuzzy(n, phrase)) return true;
      }
    }
    if (tags.isNotEmpty && p.tags.any(tags.contains)) return true;
    return false;
  }

  static List<Promise> allMatches({
    required List<String> names,
    Set<String> tags = const {},
    required List<Promise> promises,
    required DateTime now,
  }) =>
      promises.where((p) => p.isInEffect(now) && matches(p, names, tags)).toList();

  static Promise? firstMatch({
    required List<String> names,
    Set<String> tags = const {},
    required List<Promise> promises,
    required DateTime now,
  }) {
    final all = allMatches(names: names, tags: tags, promises: promises, now: now);
    return all.isEmpty ? null : all.first;
  }
}
