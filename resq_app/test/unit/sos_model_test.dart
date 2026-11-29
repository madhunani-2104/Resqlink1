import 'package:flutter_test/flutter_test.dart';
import 'package:resq_link/features/sos/models/sos_model.dart';

void main() {
  test('does not send fabricated coordinates when GPS is unavailable', () {
    final alert = SosModel(
      sosId: 'SOS-test',
      userId: 'user-id',
      userName: 'Test User',
      userPhone: '+919876543210',
      locationAvailable: false,
    );

    final payload = alert.toApiJson();
    expect(payload.containsKey('latitude'), isFalse);
    expect(payload.containsKey('longitude'), isFalse);
    expect(alert.toJson()['locationAvailable'], 0);
  });

  test('parses SOS records with missing coordinates as unavailable', () {
    final alert = SosModel.fromJson({
      'sosId': 'SOS-test',
      'userId': 'user-id',
      'userName': 'Test User',
      'userPhone': '+919876543210',
      'location': {'altitude': 0, 'accuracy': 0},
      'locationAvailable': false,
    });

    expect(alert.locationAvailable, isFalse);
    expect(alert.latitude, isNull);
    expect(alert.longitude, isNull);
  });

  test('rejects malformed, out-of-range, and legacy sentinel coordinates', () {
    for (final coordinates in [
      {'latitude': '12.3', 'longitude': 40},
      {'latitude': 91, 'longitude': 40},
      {'latitude': 0, 'longitude': 0},
    ]) {
      final alert = SosModel.fromJson({
        'sosId': 'SOS-invalid',
        'userId': 'user-id',
        'userName': 'Test User',
        'userPhone': '+919876543210',
        'location': coordinates,
        'locationAvailable': true,
      });

      expect(alert.locationAvailable, isFalse);
      expect(alert.latitude, isNull);
      expect(alert.longitude, isNull);
      expect(alert.toApiJson().containsKey('latitude'), isFalse);
    }
  });

  test(
    'accepts a valid zero latitude when GPS explicitly reports location',
    () {
      final alert = SosModel.fromJson({
        'sosId': 'SOS-valid-equator',
        'userId': 'user-id',
        'userName': 'Test User',
        'userPhone': '+919876543210',
        'location': {'latitude': 0, 'longitude': 45},
        'locationAvailable': true,
      });

      expect(alert.locationAvailable, isTrue);
      expect(alert.latitude, 0);
      expect(alert.longitude, 45);
    },
  );
}
