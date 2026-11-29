bool _hasUsableCoordinates(double? latitude, double? longitude) {
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180) {
    return false;
  }
  // (0, 0) was used as the app's no-GPS sentinel in older releases.
  return latitude != 0 || longitude != 0;
}

class SosModel {
  final String id;
  final String sosId;
  final String userId;
  final String userName;
  final String userPhone;
  final double? latitude;
  final double? longitude;
  final String address;
  final double altitude;
  final double accuracy;
  final bool locationAvailable;
  final int batteryLevel;
  final String status; // 'ACTIVE', 'ACKNOWLEDGED', 'RESCUED', 'CANCELLED'
  final String? assignedResponderId;
  final String? assignedResponderName;
  final DateTime? assignedAt;
  final String severity; // 'LOW', 'MEDIUM', 'HIGH', 'CRITICAL'
  final String? riskLevel; // 'LOW', 'MEDIUM', 'HIGH'
  final double? riskScore;
  final String riskReason;
  final DateTime? riskPredictedAt;
  final String notes;
  final bool isMeshRelayed;
  final int relayHops;
  final DateTime createdAt;

  SosModel({
    this.id = '',
    required this.sosId,
    required this.userId,
    required this.userName,
    required this.userPhone,
    this.latitude,
    this.longitude,
    this.address = '',
    this.altitude = 0.0,
    this.accuracy = 0.0,
    bool locationAvailable = false,
    this.batteryLevel = 100,
    this.status = 'ACTIVE',
    this.assignedResponderId,
    this.assignedResponderName,
    this.assignedAt,
    this.severity = 'CRITICAL',
    this.riskLevel,
    this.riskScore,
    this.riskReason = '',
    this.riskPredictedAt,
    this.notes = '',
    this.isMeshRelayed = false,
    this.relayHops = 0,
    DateTime? createdAt,
  }) : locationAvailable =
           locationAvailable && _hasUsableCoordinates(latitude, longitude),
       createdAt = createdAt ?? DateTime.now();

  factory SosModel.fromJson(Map<String, dynamic> json) {
    final location = json['location'] is Map
        ? Map<String, dynamic>.from(json['location'] as Map)
        : const <String, dynamic>{};
    final latitude = _parseCoordinate(
      location.containsKey('latitude')
          ? location['latitude']
          : json['latitude'],
      -90,
      90,
    );
    final longitude = _parseCoordinate(
      location.containsKey('longitude')
          ? location['longitude']
          : json['longitude'],
      -180,
      180,
    );
    final storedLocationAvailable = json['locationAvailable'];
    final hasCoordinates = _hasUsableCoordinates(latitude, longitude);
    final locationAvailable = storedLocationAvailable == null
        ? hasCoordinates
        : (storedLocationAvailable == true || storedLocationAvailable == 1) &&
              hasCoordinates;

    return SosModel(
      id: json['_id'] ?? json['id'] ?? '',
      sosId: json['sosId'] ?? '',
      userId: json['userId'] is Map
          ? json['userId']['_id']
          : (json['userId'] ?? ''),
      userName: json['userName'] ?? 'Victim',
      userPhone: json['userPhone'] ?? '',
      latitude: locationAvailable ? latitude : null,
      longitude: locationAvailable ? longitude : null,
      address: location.isNotEmpty
          ? location['address']?.toString() ?? ''
          : json['address']?.toString() ?? '',
      altitude: location.isNotEmpty
          ? (location['altitude'] as num? ?? 0.0).toDouble()
          : (json['altitude'] as num? ?? 0.0).toDouble(),
      accuracy: location.isNotEmpty
          ? (location['accuracy'] as num? ?? 0.0).toDouble()
          : (json['accuracy'] as num? ?? 0.0).toDouble(),
      locationAvailable: locationAvailable,
      batteryLevel: json['batteryLevel'] ?? 100,
      status: json['status'] ?? 'ACTIVE',
      assignedResponderId: json['assignedResponder'] is Map
          ? json['assignedResponder']['_id']?.toString()
          : json['assignedResponder']?.toString(),
      assignedResponderName: json['assignedResponder'] is Map
          ? json['assignedResponder']['name']?.toString()
          : null,
      assignedAt: DateTime.tryParse(json['assignedAt']?.toString() ?? ''),
      severity: json['severity'] ?? 'CRITICAL',
      riskLevel: json['riskLevel']?.toString(),
      riskScore: (json['riskScore'] as num?)?.toDouble(),
      riskReason: json['riskReason'] ?? '',
      riskPredictedAt: json['riskPredictedAt'] != null
          ? DateTime.tryParse(json['riskPredictedAt'].toString())
          : null,
      notes: json['notes'] ?? '',
      isMeshRelayed:
          json['isMeshRelayed'] == 1 || json['isMeshRelayed'] == true,
      relayHops: json['relayHops'] ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
    );
  }

  static double? _parseCoordinate(dynamic value, double min, double max) {
    if (value is! num) return null;
    final coordinate = value.toDouble();
    return coordinate.isFinite && coordinate >= min && coordinate <= max
        ? coordinate
        : null;
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'sosId': sosId,
      'userId': userId,
      'userName': userName,
      'userPhone': userPhone,
      'latitude': latitude,
      'longitude': longitude,
      'locationAvailable': locationAvailable ? 1 : 0,
      'address': address,
      'altitude': altitude,
      'accuracy': accuracy,
      'batteryLevel': batteryLevel,
      'status': status,
      if (assignedResponderId != null) 'assignedResponder': assignedResponderId,
      if (assignedResponderName != null)
        'assignedResponderName': assignedResponderName,
      if (assignedAt != null) 'assignedAt': assignedAt!.toIso8601String(),
      'severity': severity,
      'riskLevel': riskLevel,
      'riskScore': riskScore,
      'riskReason': riskReason,
      'riskPredictedAt': riskPredictedAt?.toIso8601String(),
      'notes': notes,
      'isMeshRelayed': isMeshRelayed ? 1 : 0,
      'relayHops': relayHops,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  Map<String, dynamic> toApiJson() {
    final payload = toJson();
    if (!locationAvailable) {
      payload.remove('latitude');
      payload.remove('longitude');
    }
    return payload;
  }

  String get emergencyDetails {
    final details = notes
        .split('\n')
        .where(
          (line) =>
              !line.startsWith('SOS_PHOTO_BASE64:') &&
              !line.startsWith('SOS_VOICE_BASE64:'),
        )
        .map(
          (line) => line.startsWith('SOS_MESSAGE:')
              ? line.substring('SOS_MESSAGE:'.length).trim()
              : line.trim(),
        )
        .where((line) => line.isNotEmpty)
        .join('\n');
    return details.isEmpty ? 'Not provided' : details;
  }
}
