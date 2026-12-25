/// Turns steps into distance and calories. Estimates, but always the same maths.
class ActivityCalc {
  /// Stride length is about 41.5% of height.
  static double distanceKmFromSteps(int steps, double heightCm) =>
      steps * (heightCm * 0.415 / 100) / 1000;

  /// Walking costs roughly 0.5 kcal per kg of body weight per km (net of resting).
  static double stepsKcal({
    required int steps,
    double distanceKm = 0,
    required double weightKg,
    required double heightCm,
  }) {
    final km = distanceKm > 0 ? distanceKm : distanceKmFromSteps(steps, heightCm);
    return km * weightKg * 0.5;
  }
}
