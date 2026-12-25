import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

class LocationSelection {
  final double latitude;
  final double longitude;
  final String name;

  LocationSelection({
    required this.latitude,
    required this.longitude,
    required this.name,
  });
}

class HomeController extends ChangeNotifier {
  LocationSelection? origin;
  LocationSelection? destination;
  bool isLocating = false;
  String? error;

  bool get canPlanRoute => origin != null && destination != null;

  void setOrigin(double lat, double lng, String name) {
    origin = LocationSelection(latitude: lat, longitude: lng, name: name);
    notifyListeners();
  }

  void setDestination(double lat, double lng, String name) {
    destination = LocationSelection(latitude: lat, longitude: lng, name: name);
    notifyListeners();
  }

  void swapLocations() {
    final temp = origin;
    origin = destination;
    destination = temp;
    notifyListeners();
  }

  Future<void> useCurrentLocation() async {
    isLocating = true;
    error = null;
    notifyListeners();

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        // Fallback default (Pune Center)
        setOrigin(18.5204, 73.8567, "Pune, Maharashtra");
        isLocating = false;
        notifyListeners();
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setOrigin(18.5204, 73.8567, "Pune, Maharashtra");
          isLocating = false;
          notifyListeners();
          return;
        }
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 5),
      );

      setOrigin(position.latitude, position.longitude, "Current Location");
    } catch (_) {
      // Graceful fallback to Pune
      setOrigin(18.5204, 73.8567, "Pune, Maharashtra");
    } finally {
      isLocating = false;
      notifyListeners();
    }
  }
}
