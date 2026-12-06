import 'dart:math' as math;

/// One requested frame at a time. Congestion reduces quality quickly and
/// recovers slowly; input acknowledgement latency takes precedence over FPS.
class PreviewPacer {
  int mode = 30;
  double displayHz = 60;
  int level = 2;
  double transferMs = 0, inputMs = 0;
  int _slow = 0, _stableSince = 0;
  int _inputAt = 0;
  static const profiles = [(480, 40), (640, 50), (960, 62), (1280, 72)];
  int get fps => mode == 0 ? displayHz.round().clamp(30, 240) : mode;
  int get edge => profiles[level].$1;
  int get quality => profiles[level].$2;
  String get command => 'preview $fps $edge $quality';

  void observeFrame(int milliseconds, int nowMs) {
    // A single slow key must not keep video throttled forever after recovery.
    if (nowMs - _inputAt > 2000) inputMs *= .7;
    transferMs = transferMs == 0 ? milliseconds.toDouble() : transferMs * .8 + milliseconds * .2;
    if (milliseconds > math.max(50, 2000 / fps) || inputMs > 100) {
      _stableSince = nowMs;
      if (++_slow >= 3) {
        level = math.max(0, level - 1);
        _slow = 0;
      }
    } else {
      _slow = 0;
      if (nowMs - _stableSince >= 3000) {
        level = math.min(profiles.length - 1, level + 1);
        _stableSince = nowMs;
      }
    }
  }

  void observeInput(int milliseconds, {int nowMs = 0}) {
    // React immediately to a slow input; decay only on subsequent replies.
    inputMs = math.max(milliseconds.toDouble(), inputMs * .7);
    _inputAt = nowMs;
    if (milliseconds > 100) {
      level = math.max(0, level - 1);
      _slow = 0;
    }
  }

  int delayMs(int elapsed, {bool empty = false}) {
    final period = math.max(1000 / fps, math.max(transferMs * 1.2, inputMs > 100 ? inputMs * 2 : 0));
    return math.max(empty ? 8 : 2, (period - elapsed).ceil()).clamp(2, 1000);
  }
}
