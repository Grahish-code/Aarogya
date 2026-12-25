import '../core/dates.dart';

class ChatMessage {
  final String id;
  final DateTime time;
  final String role; // user | coach
  final String text;
  final String source; // user | gemini | groq | openrouter | custom | offline | app

  const ChatMessage({
    required this.id,
    required this.time,
    required this.role,
    required this.text,
    this.source = 'user',
  });

  bool get isUser => role == 'user';

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time.toIso8601String(),
        'role': role,
        'text': text,
        'source': source,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        time: DateTime.parse(j['time'] as String),
        role: j['role'] as String,
        text: j['text'] as String,
        source: (j['source'] ?? 'user') as String,
      );
}

class ExerciseEntry {
  final String id;
  final DateTime time;
  final String name;
  final double minutes;
  final double kcal;

  const ExerciseEntry({
    required this.id,
    required this.time,
    required this.name,
    required this.minutes,
    required this.kcal,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time.toIso8601String(),
        'name': name,
        'minutes': minutes,
        'kcal': kcal,
      };

  factory ExerciseEntry.fromJson(Map<String, dynamic> j) => ExerciseEntry(
        id: j['id'] as String,
        time: DateTime.parse(j['time'] as String),
        name: j['name'] as String,
        minutes: (j['minutes'] as num).toDouble(),
        kcal: (j['kcal'] as num).toDouble(),
      );
}

class WeightEntry {
  final DateTime day;
  final double kg;

  const WeightEntry({required this.day, required this.kg});

  Map<String, dynamic> toJson() => {'day': dayKey(day), 'kg': kg};

  factory WeightEntry.fromJson(Map<String, dynamic> j) =>
      WeightEntry(day: parseDayKey(j['day'] as String), kg: (j['kg'] as num).toDouble());
}

class StepDay {
  final DateTime day;
  final int steps;
  final double distanceKm;
  final bool manual;

  const StepDay({
    required this.day,
    required this.steps,
    required this.distanceKm,
    this.manual = false,
  });

  Map<String, dynamic> toJson() => {
        'day': dayKey(day),
        'steps': steps,
        'distanceKm': distanceKm,
        'manual': manual,
      };

  factory StepDay.fromJson(Map<String, dynamic> j) => StepDay(
        day: parseDayKey(j['day'] as String),
        steps: (j['steps'] as num).toInt(),
        distanceKm: ((j['distanceKm'] ?? 0) as num).toDouble(),
        manual: (j['manual'] ?? false) as bool,
      );
}
