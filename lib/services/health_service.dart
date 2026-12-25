import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/dates.dart';
import '../models/misc.dart';

/// Reads steps and walking distance from Health Connect (Android) or
/// HealthKit (iPhone). Reading totals is cheap and does not drain the battery.
class HealthService {
  final Health _health = Health();
  bool _ready = false;
  bool _distanceOk = false;

  bool get ready => _ready;

  Future<bool> connect() async {
    try {
      if (Platform.isAndroid) {
        await Permission.activityRecognition.request();
      }
      await _health.configure();
      final stepsOk = await _health.requestAuthorization(
        [HealthDataType.STEPS],
        permissions: [HealthDataAccess.READ],
      );
      _ready = stepsOk;
      if (stepsOk) {
        try {
          _distanceOk = await _health.requestAuthorization(
            [HealthDataType.DISTANCE_DELTA],
            permissions: [HealthDataAccess.READ],
          );
        } catch (_) {
          _distanceOk = false;
        }
      }
      return _ready;
    } catch (e) {
      debugPrint('Health connect failed: $e');
      _ready = false;
      return false;
    }
  }

  /// Steps and distance for one calendar day (up to "now" for today).
  Future<StepDay?> readDay(DateTime day) async {
    if (!_ready) return null;
    final start = dayStart(day);
    final end = sameDay(day, DateTime.now()) ? DateTime.now() : addDays(start, 1);
    try {
      final steps = await _health.getTotalStepsInInterval(start, end);
      if (steps == null) return null;
      var km = 0.0;
      if (_distanceOk) {
        try {
          final points = await _health.getHealthDataFromTypes(
            types: [HealthDataType.DISTANCE_DELTA],
            startTime: start,
            endTime: end,
          );
          var meters = 0.0;
          for (final p in points) {
            final v = p.value;
            if (v is NumericHealthValue) meters += v.numericValue.toDouble();
          }
          km = meters / 1000;
        } catch (_) {
          km = 0;
        }
      }
      return StepDay(day: start, steps: steps, distanceKm: km);
    } catch (e) {
      debugPrint('Health read failed: $e');
      return null;
    }
  }
}
