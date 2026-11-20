class RideMotion {
  DateTime? _slow, _fast, _previous;
  double movingSeconds = 0;
  void resetFix() => _slow = _fast = _previous = null;

  bool? update(
    DateTime time,
    double speed, {
    required bool enabled,
    required bool paused,
  }) {
    final previous = _previous;
    if (previous != null && !time.isAfter(previous)) return null;
    if (previous != null &&
        time.difference(previous) > const Duration(seconds: 5)) {
      resetFix();
    }
    if (_previous case final last?) {
      if (!paused && speed >= 2) {
        movingSeconds += time.difference(last).inMilliseconds / 1000;
      }
    }
    _previous = time;
    if (!enabled) return null;
    if (paused) {
      _slow = null;
      _fast = speed >= 4 ? _fast ?? time : null;
      if (_fast != null && time.difference(_fast!).inSeconds >= 2) {
        resetFix();
        return false;
      }
    } else {
      _fast = null;
      _slow = speed < 2 ? _slow ?? time : null;
      if (_slow != null && time.difference(_slow!).inSeconds >= 6) {
        resetFix();
        return true;
      }
    }
    return null;
  }
}
