import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as IO;

import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/preference_service.dart';
import '../../../core/utils/logger.dart';

class MeshSocketService {
  IO.Socket? _socket;
  String? _authToken;
  String? _role;

  final StreamController<Map<String, dynamic>> _messageController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get onMessage => _messageController.stream;

  Future<void> connect({required String role}) async {
    final token = await PreferenceService.getAuthToken();
    if (token == null || token.trim().isEmpty) {
      disconnect();
      AppLogger.warning(
        'Mesh socket requires an authenticated session.',
        'MeshSocketService',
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
      socket.emit('join_user', token);
      if (role == 'rescue_team') {
        socket.emit('join_rescue_team', token);
      } else if (role == 'admin') {
        socket.emit('join_admin', token);
      }
    });
    socket.onConnectError((error) {
      AppLogger.warning(
        'Mesh socket connection failed: $error',
        'MeshSocketService',
      );
    });
    socket.onError((error) {
      AppLogger.warning('Mesh socket error: $error', 'MeshSocketService');
    });
    socket.on('mesh_message_received', _handleMessage);
    socket.connect();
  }

  void _handleMessage(dynamic data) {
    if (data is! Map || _messageController.isClosed) return;
    try {
      _messageController.add(Map<String, dynamic>.from(data));
    } catch (error) {
      AppLogger.warning(
        'Invalid mesh socket payload: $error',
        'MeshSocketService',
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
    _messageController.close();
  }
}
