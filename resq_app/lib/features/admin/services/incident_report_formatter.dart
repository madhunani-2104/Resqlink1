import 'dart:convert';

import '../../rescue_activity/models/rescue_activity_model.dart';
import '../../sos/models/sos_model.dart';

class IncidentReportFormatter {
  static String toJson(Map<String, dynamic> reportData) =>
      const JsonEncoder.withIndent('  ').convert(reportData);

  static Map<String, dynamic> activityToJson(RescueActivityModel activity) => {
    'activityId': activity.id,
    'sosId': activity.sosId,
    'responder': activity.rescuerName,
    'responderRole': activity.rescuerRole,
    'victim': activity.victimName,
    'emergency': activity.emergencyType,
    'identifiedBy': activity.identifiedBy,
    'actionsTaken': activity.actionsTaken,
    'resolution': activity.outcome,
    'status': activity.outcome,
    'latitude': activity.latitude,
    'longitude': activity.longitude,
    'address': activity.address,
    'severity': activity.severity,
    'riskLevel': activity.riskLevel,
    'riskScore': activity.riskScore,
    'feedbackRating': activity.feedbackRating,
    'feedback': activity.feedback,
    'feedbackSubmittedAt': activity.feedbackSubmittedAt?.toIso8601String(),
    'completedAt': activity.completedAt.toIso8601String(),
    'points': activity.points,
  };

  static String toCsv(
    Map<String, dynamic> reportData,
    List<SosModel> alerts,
    List<RescueActivityModel> activities,
  ) {
    final summary = reportData['summary'] as Map<String, dynamic>;
    final rows = <String>[
      'Section,Metric,Value',
      ...summary.entries.map(
        (entry) => 'Summary,${entry.key},${_csvValue(entry.value)}',
      ),
      '',
      'SOS ID,Name,Phone,Status,Latitude,Longitude,Severity,Accuracy,Battery',
      ...alerts.map(
        (alert) => [
          alert.sosId,
          alert.userName,
          alert.userPhone,
          alert.status,
          alert.latitude,
          alert.longitude,
          alert.severity,
          alert.accuracy,
          alert.batteryLevel,
        ].map(_csvValue).join(','),
      ),
      '',
      'Activity ID,SOS ID,Responder,Responder Role,Victim,Emergency,Actions,Resolution,Status,Latitude,Longitude,Address,Severity,Risk Level,Risk Score,Feedback Rating,Feedback,Completed At,Points',
      ...activities.map(
        (activity) => [
          activity.id,
          activity.sosId,
          activity.rescuerName,
          activity.rescuerRole,
          activity.victimName,
          activity.emergencyType,
          activity.actionsTaken,
          activity.outcome,
          activity.outcome,
          activity.latitude,
          activity.longitude,
          activity.address,
          activity.severity,
          activity.riskLevel,
          activity.riskScore,
          activity.feedbackRating,
          activity.feedback,
          activity.completedAt.toIso8601String(),
          activity.points,
        ].map(_csvValue).join(','),
      ),
    ];
    return rows.join('\n');
  }

  static String _csvValue(Object? value) {
    final text = value?.toString() ?? '';
    return '"${text.replaceAll('"', '""')}"';
  }
}
