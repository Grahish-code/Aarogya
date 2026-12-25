import '../core/dates.dart';
import '../logic/rules_engine.dart';
import '../logic/swap_finder.dart';
import '../models/promise.dart';

/// Used when no AI provider is available or every call failed. It uses the
/// same facts as the AI, so the advice is firm and personal, just less fluent.
class OfflineCoach {
  static String _swapLine(List<SwapOption> swaps) {
    if (swaps.isEmpty) return '';
    final items = swaps.map((s) => '${s.name} (~${s.kcal} kcal)').join(', ');
    return 'Instead try: $items.';
  }

  static String _name(String name) => name.trim().isEmpty ? '' : ', ${name.trim()}';

  /// A craving, with or without an active promise behind it.
  static String craving({
    required String name,
    required String craving,
    Promise? promise,
    required DateTime now,
    required double remaining,
    required List<SwapOption> swaps,
    String why = '',
  }) {
    final b = StringBuffer();
    if (promise != null) {
      final day = promise.dayNumber(now);
      b.write('Stop${_name(name)}. You promised no ${promise.food} for ${promise.durationDays} days. '
          'Today is day $day, ${promise.daysLeft(now)} to go. ');
      if (promise.breakCount > 0) {
        b.write('Your break count is already ${promise.breakCount}. Do not make it ${promise.breakCount + 1}. ');
      } else {
        b.write('You have kept it clean so far. Do not throw that away for ten minutes of taste. ');
      }
      if (promise.reason.trim().isNotEmpty) {
        b.write('Your own reason: "${promise.reason.trim()}". ');
      } else if (why.trim().isNotEmpty) {
        b.write('Remember why you started: "${why.trim()}". ');
      }
      b.write('A craving often fades in 15 to 20 minutes. Drink water, walk, then decide. ');
    } else {
      b.write('A craving is not an order${_name(name)}. ');
      if (remaining >= 0) {
        b.write('You have ${remaining.round()} kcal left today, so decide on purpose instead of on impulse. ');
      } else {
        b.write('You are already ${(-remaining).round()} kcal over today, so this would only add to it. ');
      }
      if (why.trim().isNotEmpty) b.write('Remember why you started: "${why.trim()}". ');
    }
    b.write(_swapLine(swaps));
    return b.toString().trim();
  }

  /// Right after a promise was broken.
  static String promiseBroken({
    required String name,
    required Promise promise,
    required DateTime now,
    required List<SwapOption> swaps,
  }) {
    final n = promise.breakCount;
    final b = StringBuffer();
    b.write('That was a break of your ${promise.food} promise${_name(name)}. Break count: $n. ');
    if (promise.breakRule == 'resetTimer') {
      b.write('The timer restarts today, so the ${promise.durationDays} days start again. ');
    } else {
      b.write('The deadline stays (${promise.daysLeft(now)} days left), the count stays on the screen. ');
    }
    b.write('One slip is information, not a verdict. Two in a row is a habit forming. Next craving: use the swap, not the excuse. ');
    b.write(_swapLine(swaps));
    return b.toString().trim();
  }

  /// General question fallback when the AI model is unavailable/down.
  static String generic({
    required String name,
    required double remaining,
    required List<Alert> alerts,
    required List<SwapOption> swaps,
    String why = '',
    String todayLog = '',
    String promiseNote = '',
  }) {
    final b = StringBuffer();
    b.writeln('Sorry, I think the model is down right now so I can\'t answer your question.');
    b.writeln();
    b.writeln('Your today\'s food log is: ${todayLog.trim().isEmpty ? 'Nothing logged yet.' : todayLog.trim()}');
    if (promiseNote.trim().isNotEmpty) {
      b.writeln('Just remember your promise "${promiseNote.trim()}"');
    } else if (why.trim().isNotEmpty) {
      b.writeln('Just remember why you started: "${why.trim()}"');
    }
    b.writeln('And eat healthy.');
    b.write('Thank you and sorry for the inconvenience.');
    return b.toString().trim();
  }

  /// A short note about a finished day, shown after the 12 am scoring.
  static String dayReview({
    required String verdict,
    required int score,
    required List<String> reasons,
    required DateTime day,
  }) {
    final label = verdict == 'healthy' ? 'Healthy' : (verdict == 'unfit' ? 'Unfit' : 'Not logged');
    return '${fmtDate(day)}: $label ($score/100). ${reasons.take(3).join('; ')}.';
  }
}
