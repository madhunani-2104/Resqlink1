import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resq_link/core/database/db_helper.dart';

void main() {
  test('offline SOS records retain unavailable coordinates as null', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });
    final sosId = 'SOS-offline-${DateTime.now().microsecondsSinceEpoch}';
    await DBHelper.instance.insertSosAlert({
      'sosId': sosId,
      'userId': 'user-id',
      'userName': 'Test User',
      'userPhone': '+911234567890',
      'latitude': null,
      'longitude': null,
      'locationAvailable': 0,
      'batteryLevel': 100,
      'severity': 'CRITICAL',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
    });

    final savedAlert = (await DBHelper.instance.getSosAlerts()).singleWhere(
      (alert) => alert['sosId'] == sosId,
    );

    expect(savedAlert['latitude'], isNull);
    expect(savedAlert['longitude'], isNull);
    expect(savedAlert['locationAvailable'], 0);

    await DBHelper.instance.clearAllData();
  });
}
