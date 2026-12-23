import 'dart:async';

import 'package:clock/clock.dart';

/// A countdown towards a wall-clock deadline (spec 7.3).
///
/// The remaining time is recomputed from [clock] on every tick instead of
/// being decremented, so it stays right after the app has been in the
/// background (when timers do not fire) or a tick came late.
final class DeadlineCountdown {
  DeadlineCountdown(this._onTick);

  /// Receives the seconds left, rounded up; the last call receives 0.
  final void Function(int secondsLeft) _onTick;

  Timer? _timer;
  DateTime? _deadline;

  /// Seconds left until [deadline] at [now], rounded up; never negative.
  static int secondsUntil(DateTime? deadline, DateTime now) {
    if (deadline == null) {
      return 0;
    }
    final int millis = deadline.difference(now).inMilliseconds;
    return millis <= 0 ? 0 : (millis + 999) ~/ 1000;
  }

  /// Seconds left right now.
  int get secondsLeft => secondsUntil(_deadline, clock.now());

  /// (Re)starts the countdown for [seconds] from now and returns the
  /// seconds left, i.e. [seconds] (or 0 when it is not positive).
  int start(int seconds) {
    _timer?.cancel();
    _deadline = clock.now().add(Duration(seconds: seconds < 0 ? 0 : seconds));
    final int left = secondsLeft;
    if (left > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
        final int remaining = secondsLeft;
        if (remaining == 0) {
          timer.cancel();
        }
        _onTick(remaining);
      });
    }
    return left;
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
