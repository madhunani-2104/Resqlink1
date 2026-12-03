import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as IO;

import '../constants/api_endpoints.dart';
import 'preference_service.dart';
import '../utils/logger.dart';

class SosSocketService {
  IO.Socket? _socket;
  String? _authToken;
  String? _role;

  final StreamController<Map<String, dynamic>> _newAlertController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _statusController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _emergencyController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _dispatchController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get onNewAlert => _newAlertController.stream;
  Stream<Map<String, dynamic>> get onStatusUpdated => _statusController.stream;
  Stream<Map<String, dynamic>> get onEmergencyAlert =>
      _emergencyController.stream;
  Stream<Map<String, dynamic>> get onDispatchUpdated =>
      _dispatchController.stream;

  Future<void> connect({required String role}) async {
    final token = await PreferenceService.getAuthToken();
    if (token == null || token.trim().isEmpty) {
      disconnect();
      AppLogger.warning(
        'SOS socket requires an authenticated session.',
        'SosSocketService',
      );
      return;
    }
    if (_socket != null && _authToken == token && _role == role) return;
    disconnect();

    final apiUri = Uri.parse(ApiEndpoints.baseUrl);
    final socketUrl = apiUri
        .replace(path: '', query: null, fragment: null)
        .toString();
    final socket = IO.io(
      socketUrl,
      IO.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(10)
          .build(),
    );
    _socket = socket;
    _authToken = token;
    _role = role;

    socket.onConnect((_) {
      if (role == 'rescue_team') {
        socket.emit('join_rescue_team', token);
      } else if (role == 'admin') {
        socket.emit('join_admin', token);
      } else if (role == 'user') {
        socket.emit('join_user', token);
      }
    });
    socket.onConnectError((error) {
      AppLogger.warning(
        'SOS socket connection failed: $error',
        'SosSocketService',
      );
    });
    socket.onError((error) {
      AppLogger.warning('SOS socket error: $error', 'SosSocketService');
    });
    socket.onDisconnect((_) {
      AppLogger.info('SOS socket disconnected', 'SosSocketService');
    });

    socket.on(
      'new_sos_alert',
      (data) => _addPayload(_newAlertController, data),
    );
    socket.on(
      'sos_emergency_alert',
      (data) => _addPayload(_emergencyController, data),
    );
    socket.on(
      'sos_status_updated',
      (data) => _addPayload(_statusController, data),
    );
    socket.on(
      'dispatch_updated',
      (data) => _addPayload(_dispatchController, data),
    );
    socket.connect();
  }

  void _addPayload(
    StreamController<Map<String, dynamic>> controller,
    dynamic data,
  ) {
    if (data is! Map || controller.isClosed) return;
    try {
      controller.add(Map<String, dynamic>.from(data));
    } catch (error) {
      AppLogger.warning(
        'Invalid SOS socket payload: $error',
        'SosSocketService',
      );
    }
  }

  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _authToken = null;
    _role = null;
  }

  void dispose() {
    disconnect();
    _newAlertController.close();
    _statusController.close();
    _emergencyController.close();
    _dispatchController.close();
  }
}
