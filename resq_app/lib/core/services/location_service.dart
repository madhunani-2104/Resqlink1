import 'package:geolocator/geolocator.dart';

import '../utils/logger.dart';

class LocationService {
  static bool _isUsablePosition(Position position) {
    final latitude = position.latitude;
    final longitude = position.longitude;
    return latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180 &&
        (latitude != 0 || longitude != 0);
  }

  /// Request GPS permissions and fetch the device's current position.
  /// Returns null when location services/permissions are unavailable instead
  /// of fabricating coordinates.
  static Future<Position?> getCurrentPosition({
    bool requestPermission = true,
  }) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        AppLogger.warning(
          'Location services are disabled on device.',
          'LocationService',
        );
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        if (!requestPermission) {
          AppLogger.warning(
            'Location permission was not granted.',
            'LocationService',
          );
          return null;
        }
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        AppLogger.warning('Location permission was denied.', 'LocationService');
        return null;
      }

      if (permission == LocationPermission.deniedForever) {
        AppLogger.warning(
          'Location permission is permanently denied.',
          'LocationService',
        );
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!_isUsablePosition(position)) {
        AppLogger.warning(
          'GPS returned an invalid or unavailable coordinate.',
          'LocationService',
        );
        return null;
      }
      return position;
    } on LocationServiceDisabledException {
      AppLogger.warning(
        'Location services became unavailable while reading GPS.',
        'LocationService',
      );
      return null;
    } on PermissionDeniedException {
      AppLogger.warning(
        'Location permission was denied while reading GPS.',
        'LocationService',
      );
      return null;
    } catch (e) {
      AppLogger.error(
        'Error fetching current GPS position',
        e,
        null,
        'LocationService',
      );
      return null;
    }
  }

  static Future<Stream<Position>?> getPositionStream({
    bool requestPermission = true,
  }) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        AppLogger.warning(
          'Location services are disabled on device.',
          'LocationService',
        );
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        if (!requestPermission) {
          AppLogger.warning(
            'Location permission was not granted.',
            'LocationService',
          );
          return null;
        }
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        AppLogger.warning(
          'Location permission is unavailable.',
          'LocationService',
        );
        return null;
      }

      return Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 5,
        ),
      ).where(_isUsablePosition);
    } on LocationServiceDisabledException {
      AppLogger.warning(
        'Location services became unavailable while starting GPS updates.',
        'LocationService',
      );
      return null;
    } on PermissionDeniedException {
      AppLogger.warning(
        'Location permission was denied while starting GPS updates.',
        'LocationService',
      );
      return null;
    } catch (e) {
      AppLogger.error(
        'Error starting GPS position updates',
        e,
        null,
        'LocationService',
      );
      return null;
    }
  }
}
