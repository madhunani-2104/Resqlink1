import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:resq_link/features/admin/services/incident_report_formatter.dart';
import 'package:resq_link/features/rescue_activity/models/rescue_activity_model.dart';
import 'package:resq_link/features/sos/models/sos_model.dart';

void main() {
  final alert = SosModel(
    sosId: 'SOS-TEST-1',
    userId: 'user-test',
    userName: 'Test, Person',
    userPhone: 'TEST-PHONE',
    latitude: 12.34,
    longitude: 56.78,
    locationAvailable: true,
    accuracy: 7.2,
    batteryLevel: 80,
    severity: 'HIGH',
    status: 'ACTIVE',
    createdAt: DateTime.utc(2026),
  );
  final activity = RescueActivityModel(
    id: 'ACT-TEST-1',
    sosId: alert.sosId,
    viewerRole: 'admin',
    rescuerName: 'Alex',
    rescuerRole: 'rescue_team',
    emergencyType: 'Medical',
    identifiedBy: 'Unit 1',
    actionsTaken: 'Moved, treated',
    outcome: 'Resolved',
    victimName: 'Test Person',
    latitude: 12.34,
    longitude: 56.78,
    address: 'Some "Street"',
    severity: 'HIGH',
    riskLevel: 'HIGH',
    riskScore: 75,
    completedAt: DateTime.utc(2026),
    feedback: 'Recovered',
    feedbackRating: 5,
    feedbackSubmittedAt: DateTime.utc(2026),
    points: 10,
  );
  final reportData = <String, dynamic>{
    'generatedAt': '2026-01-01T00:00:00.000Z',
    'summary': {'totalUsers': 4, 'activeSosCount': 1},
    'activeSos': [alert.toJson()],
    'completedRescueActivities': [
      IncidentReportFormatter.activityToJson(activity),
    ],
  };

  test('JSON formatter preserves report fields and values', () {
    final decoded = jsonDecode(IncidentReportFormatter.toJson(reportData));

    expect(decoded, equals(reportData));
    expect(decoded['activeSos'][0]['sosId'], 'SOS-TEST-1');
    expect(decoded['completedRescueActivities'][0]['identifiedBy'], 'Unit 1');
  });

  test('CSV formatter preserves report values and escapes CSV fields', () {
    final csv = IncidentReportFormatter.toCsv(reportData, [alert], [activity]);

    expect(csv, contains('Summary,totalUsers,"4"'));
    expect(
      csv,
      contains(
        '"SOS-TEST-1","Test, Person","TEST-PHONE","ACTIVE",'
        '"12.34","56.78","HIGH","7.2","80"',
      ),
    );
    expect(
      csv,
      contains(
        '"ACT-TEST-1","SOS-TEST-1","Alex","rescue_team","Test Person",'
        '"Medical","Moved, treated","Resolved","Resolved","12.34","56.78",'
        '"Some ""Street""","HIGH","HIGH","75.0","5","Recovered",'
        '"2026-01-01T00:00:00.000Z","10"',
      ),
    );
  });
}
