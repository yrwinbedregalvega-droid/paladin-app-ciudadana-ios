import 'package:wakelock_plus/wakelock_plus.dart';

class WakelockService {
  static int _activeLocks = 0;

  static Future<void> requestWakeLock() async {
    _activeLocks++;
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  static Future<void> releaseWakeLock() async {
    if (_activeLocks > 0) _activeLocks--;
    if (_activeLocks == 0) {
      try {
        await WakelockPlus.disable();
      } catch (_) {}
    }
  }
}
