import 'dart:async';
import 'package:flutter/material.dart';

class InactivityTimerService {
  static final InactivityTimerService _instance = InactivityTimerService._internal();
  factory InactivityTimerService() => _instance;
  InactivityTimerService._internal();

  Timer? _timer;
  final Duration _inactivityDuration = const Duration(minutes: 2);
  final Set<String> _activeHolders = <String>{};

  VoidCallback? onTimeout;

  void setSosOrWellnessActive(bool isActive, {String holder = 'default'}) {
    if (isActive) {
      _activeHolders.add(holder);
    } else {
      _activeHolders.remove(holder);
    }

    if (_activeHolders.isNotEmpty) {
      _timer?.cancel();
    } else {
      resetTimer();
    }
  }

  void resetTimer() {
    _timer?.cancel();
    if (_activeHolders.isEmpty) {
      _timer = Timer(_inactivityDuration, _handleTimeout);
    }
  }

  void _handleTimeout() {
    if (_activeHolders.isEmpty && onTimeout != null) {
      onTimeout!();
    }
  }

  void dispose() {
    _timer?.cancel();
  }
}
