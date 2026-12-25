import '../config/app_config.dart';

class AppSettings {
  final int stepTarget;
  final int lateHour;
  final bool remindersOn;
  final int breakfastMin; // minutes since midnight
  final int lunchMin;
  final int eveningMin;
  final int dinnerMin;
  final int promiseMin;

  const AppSettings({
    this.stepTarget = AppConfig.defaultStepTarget,
    this.lateHour = AppConfig.defaultLateNightHour,
    this.remindersOn = true,
    this.breakfastMin = 9 * 60 + 30,
    this.lunchMin = 14 * 60,
    this.eveningMin = 18 * 60 + 30,
    this.dinnerMin = 21 * 60,
    this.promiseMin = 8 * 60,
  });

  AppSettings copyWith({
    int? stepTarget,
    int? lateHour,
    bool? remindersOn,
    int? breakfastMin,
    int? lunchMin,
    int? eveningMin,
    int? dinnerMin,
    int? promiseMin,
  }) =>
      AppSettings(
        stepTarget: stepTarget ?? this.stepTarget,
        lateHour: lateHour ?? this.lateHour,
        remindersOn: remindersOn ?? this.remindersOn,
        breakfastMin: breakfastMin ?? this.breakfastMin,
        lunchMin: lunchMin ?? this.lunchMin,
        eveningMin: eveningMin ?? this.eveningMin,
        dinnerMin: dinnerMin ?? this.dinnerMin,
        promiseMin: promiseMin ?? this.promiseMin,
      );

  Map<String, dynamic> toJson() => {
        'stepTarget': stepTarget,
        'lateHour': lateHour,
        'remindersOn': remindersOn,
        'breakfastMin': breakfastMin,
        'lunchMin': lunchMin,
        'eveningMin': eveningMin,
        'dinnerMin': dinnerMin,
        'promiseMin': promiseMin,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    const d = AppSettings();
    return AppSettings(
      stepTarget: (j['stepTarget'] ?? d.stepTarget) as int,
      lateHour: (j['lateHour'] ?? d.lateHour) as int,
      remindersOn: (j['remindersOn'] ?? d.remindersOn) as bool,
      breakfastMin: (j['breakfastMin'] ?? d.breakfastMin) as int,
      lunchMin: (j['lunchMin'] ?? d.lunchMin) as int,
      eveningMin: (j['eveningMin'] ?? d.eveningMin) as int,
      dinnerMin: (j['dinnerMin'] ?? d.dinnerMin) as int,
      promiseMin: (j['promiseMin'] ?? d.promiseMin) as int,
    );
  }
}
