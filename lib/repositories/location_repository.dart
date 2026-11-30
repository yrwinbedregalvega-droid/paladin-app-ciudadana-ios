import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class LocationRepository {
  StreamSubscription<Position>? _positionStreamSubscription;
  Position? _currentPosition;

  Position? get currentPosition => _currentPosition;

  LocationSettings _settings({Duration? timeLimit, int distanceFilter = 0}) {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilter,
        forceLocationManager: true,
        timeLimit: timeLimit,
      );
    }
    return LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: distanceFilter,
      timeLimit: timeLimit,
    );
  }

  Stream<Position> watchPosition() {
    return Geolocator.getPositionStream(
      locationSettings: _settings(distanceFilter: 10),
    ).map((Position position) {
      _currentPosition = position;
      return position;
    });
  }

  void startTracking() {
    _positionStreamSubscription = watchPosition().listen((Position position) {
      _currentPosition = position;
    });
  }

  void stopTracking() {
    _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
  }

  Future<Position> getCurrentPositionJustInTime() async {
    if (_currentPosition != null) {
      return _currentPosition!;
    }
    
    // Just-in-time fallback
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: _settings(timeLimit: const Duration(seconds: 8)),
      );
      _currentPosition = position;
      return position;
    } catch (e) {
      rethrow;
    }
  }
}
