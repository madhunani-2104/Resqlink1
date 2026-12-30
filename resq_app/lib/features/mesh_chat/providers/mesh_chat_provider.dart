import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/chat_message.dart';
import '../models/mesh_peer.dart';

import '../services/mesh_router.dart';
import '../services/ble_service.dart';
import '../services/wifi_direct_service.dart';
import '../services/web_simulation_service.dart';
import '../services/mesh_socket_service.dart';

import '../../../core/utils/mesh_packet.dart';
import '../../../core/database/db_helper.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/file_transfer_service.dart';

class MeshChatProvider extends ChangeNotifier {
  // ============================================================
  // SERVICES
  // ============================================================

  late final MeshRouter _meshRouter;

  late final BleService _bleService;

  late final WifiDirectService _wifiDirectService;

  late final WebSimulationService _webSimService;

  late final MeshSocketService _socketService;

  final DioClient _dioClient = DioClient();

  final FileTransferService _fileTransferService = FileTransferService();

  // ============================================================
  // USER
  // ============================================================

  String currentUserId;
  String role;

  // ============================================================
  // DATA
  // ============================================================

  final List<ChatMessage> _messages = [];

  final Map<String, MeshPeer> _peersById = {};

  final Map<String, String> _deliveryStatusByPacketId = {};
  final Set<String> _inFlightFileKeys = {};

  // ============================================================
  // SUBSCRIPTIONS
  // ============================================================

  StreamSubscription<MeshPacket>? _packetSubscription;

  StreamSubscription<Map<String, dynamic>>? _socketMessageSubscription;

  // ============================================================
  // STATE
  // ============================================================

  bool _isMeshActive = false;

  int _simulatedPeersCount = 3;

  String? _lastFileTransferError;

  String? get lastFileTransferError => _lastFileTransferError;
  String? get lastDownloadError => _fileTransferService.lastDownloadError;

  // ============================================================
  // GETTERS
  // ============================================================

  List<ChatMessage> get messages {
    return List.unmodifiable(_messages);
  }

  List<MeshPeer> get peers {
    final result = _peersById.values.toList();

    result.sort((a, b) => b.lastSeen.compareTo(a.lastSeen));

    return result;
  }

  bool get isMeshActive {
    return _isMeshActive;
  }

  int get activePeersCount {
    if (kIsWeb) {
      return _simulatedPeersCount;
    }

    return _peersById.length;
  }

  Map<String, String> get deliveryStatusByPacketId {
    return Map.unmodifiable(_deliveryStatusByPacketId);
  }

  // ============================================================
  // CONSTRUCTOR
  // ============================================================

  MeshChatProvider(this.currentUserId, {this.role = 'user'}) {
    _meshRouter = MeshRouter(localNodeId: currentUserId);

    _bleService = BleService(
      meshRouter: _meshRouter,
      onPeerDiscovered: _upsertPeer,
    );

    _wifiDirectService = WifiDirectService(
      meshRouter: _meshRouter,
      onPeerDiscovered: _upsertPeer,
    );

    _webSimService = WebSimulationService(meshRouter: _meshRouter);

    _socketService = MeshSocketService();

    _listenToPackets(currentUserId);

    _listenToSocketMessages(currentUserId);

    _loadServerMessages(currentUserId);

    _socketService.connect(role: role);

    _loadHistoricalMessages(currentUserId);

    startMeshNetworking();
  }

  void updateIdentity(String userId, String userRole) {
    if (currentUserId == userId && role == userRole) return;

    currentUserId = userId;
    role = userRole;
    _meshRouter.localNodeId = userId;
    _messages.clear();
    _deliveryStatusByPacketId.clear();
    _packetSubscription?.cancel();
    _socketMessageSubscription?.cancel();
    _listenToPackets(userId);
    _listenToSocketMessages(userId);
    _socketService.disconnect();
    if (userRole.isNotEmpty) {
      _socketService.connect(role: userRole);
      _loadServerMessages(userId);
      _loadHistoricalMessages(userId);
    }
    notifyListeners();
  }

  void disconnectRealtime() {
    _socketService.disconnect();
  }

  // ============================================================
  // PACKET LISTENER
  // ============================================================

  void _listenToPackets(String userId) {
    _packetSubscription = _meshRouter.onPacketReceived.listen((packet) async {
      // ------------------------------------------------------
      // SOS
      // ------------------------------------------------------

      if (packet.packetType == MeshPacketType.sosBeacon) {
        final locationText = packet.latitude != null && packet.longitude != null
            ? '${packet.latitude}, ${packet.longitude}'
            : 'Location unavailable';
        NotificationService.showEmergencySosAlert(
          victimName: packet.senderName,
          locationText: locationText,
          sosId: packet.packetId,
        );
      }

      // ------------------------------------------------------
      // ACK
      // ------------------------------------------------------

      if (packet.packetType == MeshPacketType.ack) {
        final originalPacketId = packet.receiverId;

        _deliveryStatusByPacketId[originalPacketId] = 'Delivered';

        notifyListeners();

        return;
      }

      // ------------------------------------------------------
      // CHAT
      // ------------------------------------------------------

      _addMessageIfRelevant(packet, userId);

      // ------------------------------------------------------
      // ACKNOWLEDGE
      // ------------------------------------------------------

      if (packet.senderId != currentUserId) {
        await _sendAcknowledgement(packet);
      }

      // ------------------------------------------------------
      // RELAY
      // ------------------------------------------------------

      await _relayPendingPackets();
    });
  }

  // ============================================================
  // SOCKET LISTENER
  // ============================================================

  void _listenToSocketMessages(String userId) {
    _socketMessageSubscription = _socketService.onMessage.listen((raw) {
      try {
        final packet = MeshPacket.fromJson(raw);

        _addMessageIfRelevant(packet, userId);
      } catch (_) {
        // Ignore malformed socket packets.
      }
    });
  }

  // ============================================================
  // CHECK RELEVANT MESSAGE
  // ============================================================

  bool _isRelevantToUser(MeshPacket packet, String userId) {
    if (packet.packetType != MeshPacketType.chat) {
      return false;
    }

    // ----------------------------------------------------------
    // Broadcast
    // ----------------------------------------------------------

    if (packet.receiverId == 'BROADCAST') {
      return true;
    }
    if (packet.receiverId == 'RESPONDERS_OPS') {
      return role == 'rescue_team' || role == 'admin';
    }

    // ----------------------------------------------------------
    // Direct message
    // ----------------------------------------------------------

    return packet.senderId == userId || packet.receiverId == userId;
  }

  // ============================================================
  // ADD MESSAGE
  // ============================================================

  void _addMessageIfRelevant(MeshPacket packet, String userId) {
    if (!_isRelevantToUser(packet, userId)) {
      return;
    }

    // ----------------------------------------------------------
    // Prevent duplicates
    // ----------------------------------------------------------

    final alreadyExists = _messages.any(
      (message) => message.packetId == packet.packetId,
    );

    if (alreadyExists) {
      return;
    }

    final message = ChatMessage.fromMeshPacket(packet, userId);

    _messages.add(message);

    _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    notifyListeners();
  }

  // ============================================================
  // UPDATE PEER
  // ============================================================

  void _upsertPeer(Map<String, dynamic> rawPeer) {
    try {
      final peer = MeshPeer.fromJson(rawPeer);

      if (peer.id.isEmpty) {
        return;
      }

      _peersById[peer.id] = peer;

      notifyListeners();
    } catch (_) {
      // Ignore invalid peer data.
    }
  }

  // ============================================================
  // RELAY
  // ============================================================

  Future<void> _relayPendingPackets() async {
    if (kIsWeb) {
      return;
    }

    final pendingPackets = _meshRouter.getPendingRelayPackets();

    for (final packet in pendingPackets) {
      try {
        await Future.wait([
          _bleService.broadcastPacket(packet),
          _wifiDirectService.sendPacketP2P(packet),
        ]);
      } catch (_) {
        // Continue relaying other packets.
      }
    }
  }

  // ============================================================
  // LOAD LOCAL MESSAGES
  // ============================================================

  Future<void> _loadHistoricalMessages(String userId) async {
    try {
      final dbRows = await DBHelper.instance.getMessages();

      for (final row in dbRows) {
        try {
          final packet = MeshPacket.fromJson(row);

          _addMessageIfRelevant(packet, userId);
        } catch (_) {
          // Ignore invalid database packet.
        }
      }

      _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));

      notifyListeners();
    } catch (_) {
      // Offline database failure.
    }
  }

  // ============================================================
  // LOAD SERVER MESSAGES
  // ============================================================

  Future<void> _loadServerMessages(String userId) async {
    try {
      final response = await _dioClient.instance.get(
        ApiEndpoints.meshMessages,
        queryParameters: {'limit': 200},
      );

      final responseData = response.data;

      if (responseData is! Map) {
        return;
      }

      final data = responseData['data'];

      if (data is! List) {
        return;
      }

      for (final row in data) {
        try {
          if (row is Map<String, dynamic>) {
            _addMessageIfRelevant(MeshPacket.fromJson(row), userId);
          } else if (row is Map) {
            _addMessageIfRelevant(
              MeshPacket.fromJson(Map<String, dynamic>.from(row)),
              userId,
            );
          }
        } catch (_) {
          // Ignore invalid server message.
        }
      }

      _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));

      notifyListeners();
    } catch (_) {
      // Offline mode.
    }
  }

  // ============================================================
  // START MESH
  // ============================================================

  void startMeshNetworking() {
    _isMeshActive = true;

    if (kIsWeb) {
      _webSimService.startWebMeshSimulation();
    } else {
      _bleService.startBleScanning();

      _wifiDirectService.discoverPeers();
    }

    notifyListeners();
  }

  // ============================================================
  // SEND TEXT
  // ============================================================

  Future<void> sendMessage({
    required String senderId,
    required String senderName,
    required String text,
    String receiverId = 'BROADCAST',
  }) async {
    final cleanText = text.trim();

    if (cleanText.isEmpty) {
      return;
    }

    final packet = MeshPacket(
      packetId: 'PKT-${DateTime.now().millisecondsSinceEpoch}',
      senderId: senderId,
      senderName: senderName,
      receiverId: receiverId,
      content: cleanText,
      packetType: MeshPacketType.chat,
      ttl: 7,
    );

    // ----------------------------------------------------------
    // LOCAL
    // ----------------------------------------------------------

    await _meshRouter.processIncomingPacket(packet);

    _deliveryStatusByPacketId[packet.packetId] = 'Sent to mesh';

    notifyListeners();

    // ----------------------------------------------------------
    // SERVER
    // ----------------------------------------------------------

    try {
      await _dioClient.instance.post(
        ApiEndpoints.meshMessage,
        data: packet.toJson(),
      );

      _deliveryStatusByPacketId[packet.packetId] = 'Delivered';

      notifyListeners();
    } catch (_) {
      // Offline mode.
    }

    // ----------------------------------------------------------
    // MESH
    // ----------------------------------------------------------

    try {
      if (!kIsWeb) {
        await Future.wait([
          _bleService.broadcastPacket(packet),
          _wifiDirectService.sendPacketP2P(packet),
        ]);
      } else {
        _webSimService.simulateIncomingPacket(packet);
      }
    } catch (_) {
      // Mesh failure does not delete local message.
    }
  }

  // ============================================================
  // SEND VOICE MESSAGE
  // ============================================================

  Future<bool> sendVoiceMessage({
    required String senderId,
    required String senderName,
    required String voicePayload,
    required String receiverId,
    String? recordingPath,
    void Function(int sent, int total)? onUploadProgress,
  }) async {
    final cleanPayload = voicePayload.trim();

    if (cleanPayload.isEmpty) {
      return false;
    }

    if (recordingPath != null && recordingPath.isNotEmpty) {
      final isWebRecording = recordingPath == 'web-recording';
      if (!isWebRecording) {
        final recordingName = recordingPath.split(RegExp(r'[/\\]')).last;
        final fileSent = await sendFile(
          senderId: senderId,
          senderName: senderName,
          path: recordingPath,
          receiverId: receiverId,
          fileName: recordingName.isNotEmpty ? recordingName : 'voice_message.m4a',
          mimeType: 'audio/mp4',
          fileSize: 0,
          onUploadProgress: onUploadProgress,
        );
        if (fileSent) {
          return true;
        }
        // Only fall back to inline base64 packet if it fits the 10,000-char limit.
        if (cleanPayload.length + 'VOICE_MESSAGE_BASE64:'.length > 10000) {
          return false;
        }
      }
    }

    final packet = MeshPacket(
      packetId: 'VOICE-${DateTime.now().millisecondsSinceEpoch}',
      senderId: senderId,
      senderName: senderName,
      receiverId: receiverId,
      content: 'VOICE_MESSAGE_BASE64:$cleanPayload',
      packetType: MeshPacketType.chat,
      ttl: 7,
    );

    // ----------------------------------------------------------
    // LOCAL
    // ----------------------------------------------------------

    await _meshRouter.processIncomingPacket(packet);

    _deliveryStatusByPacketId[packet.packetId] = 'Sent to mesh';

    notifyListeners();

    bool delivered = false;

    // ----------------------------------------------------------
    // SERVER
    // ----------------------------------------------------------

    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.meshMessage,
        data: packet.toJson(),
      );

      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300 &&
          response.data is Map &&
          response.data['success'] == true) {
        _lastFileTransferError = null;
        _deliveryStatusByPacketId[packet.packetId] = 'Delivered';
        delivered = true;
      } else {
        _lastFileTransferError = response.data is Map
            ? response.data['message']?.toString()
            : null;
        _lastFileTransferError ??=
            'The server did not confirm the voice message.';
      }
      notifyListeners();
    } catch (error) {
      _lastFileTransferError = 'Voice message upload failed: $error';
    }

    // ----------------------------------------------------------
    // MESH
    // ----------------------------------------------------------

    try {
      if (!kIsWeb) {
        await Future.wait([
          _bleService.broadcastPacket(packet),
          _wifiDirectService.sendPacketP2P(packet),
        ]);

        delivered = true;
      } else {
        _webSimService.simulateIncomingPacket(packet);

        delivered = true;
      }
    } catch (_) {
      // Mesh transmission failed.
    }

    return delivered;
  }

  // ============================================================
  // SEND FILE
  // ============================================================

  Future<bool> sendFile({
    required String senderId,
    required String senderName,
    required String path,
    required String receiverId,
    required String fileName,
    required String mimeType,
    required int fileSize,
    void Function(int sent, int total)? onUploadProgress,
  }) async {
    _lastFileTransferError = null;
    final transferKey = '$receiverId::$path';
    if (!_inFlightFileKeys.add(transferKey)) {
      _lastFileTransferError = 'This file is already being sent.';
      return false;
    }
    try {
      // --------------------------------------------------------
      // Read local copy for offline transfer (up to 512 KB for Wi-Fi Direct).
      // --------------------------------------------------------

      final inlineBase64 = await _fileTransferService.readInlineBase64(
        path,
        maxBytes: 512 * 1024,
      );

      // --------------------------------------------------------
      // Upload to server.
      // --------------------------------------------------------

      final uploaded = await _fileTransferService.upload(
        path: path,
        receiverId: receiverId,
        fileName: fileName,
        mimeType: mimeType,
        onSendProgress: onUploadProgress,
      );

      // --------------------------------------------------------
      // If neither server upload nor local inline
      // representation is available, fail.
      // --------------------------------------------------------

      if (uploaded == null && inlineBase64 == null) {
        _lastFileTransferError =
            _fileTransferService.lastUploadError ??
            'The file could not be uploaded or queued for mesh delivery.';
        return false;
      }

      final inlineFileSize = inlineBase64 == null
          ? fileSize
          : base64Decode(inlineBase64).length;
      final fileId =
          uploaded?.fileId ??
          'LOCAL-${DateTime.now().millisecondsSinceEpoch}.bin';

      final metadata = <String, dynamic>{
        'fileId': fileId,
        'fileName': uploaded?.name ?? fileName,
        'mimeType': uploaded?.mimeType ?? mimeType,
        'fileSize': uploaded?.size ?? inlineFileSize,
        'downloadPath': uploaded?.downloadPath ?? '',
        'inlineBase64': inlineBase64,
      };

      final packet = MeshPacket(
        packetId: 'FILE-${DateTime.now().millisecondsSinceEpoch}',
        senderId: senderId,
        senderName: senderName,
        receiverId: receiverId,
        content: 'FILE_ATTACHMENT:${jsonEncode(metadata)}',
        packetType: MeshPacketType.chat,
        ttl: 7,
      );

      // --------------------------------------------------------
      // LOCAL
      // --------------------------------------------------------

      await _meshRouter.processIncomingPacket(packet);

      _deliveryStatusByPacketId[packet.packetId] = uploaded == null
          ? 'Sent to mesh (offline)'
          : 'Sent to mesh';

      notifyListeners();

      // --------------------------------------------------------
      // SERVER MESSAGE
      // --------------------------------------------------------

      if (uploaded != null) {
        try {
          final serverMetadata = Map<String, dynamic>.from(metadata)
            ..remove('inlineBase64');
          final response = await _dioClient.instance.post(
            ApiEndpoints.meshMessage,
            data: {
              ...packet.toJson(),
              'content': 'FILE_ATTACHMENT:${jsonEncode(serverMetadata)}',
            },
          );

          if (response.statusCode != null &&
              response.statusCode! >= 200 &&
              response.statusCode! < 300 &&
              response.data is Map &&
              response.data['success'] == true) {
            _deliveryStatusByPacketId[packet.packetId] = 'Delivered';
          } else {
            _lastFileTransferError = response.data is Map
                ? response.data['message']?.toString()
                : null;
            _lastFileTransferError ??=
                'The server did not confirm the message attachment.';
          }
          notifyListeners();
        } catch (error) {
          _lastFileTransferError =
              'The file uploaded, but the server did not confirm the chat message: $error';
        }
      }

      // --------------------------------------------------------
      // MESH
      // --------------------------------------------------------

      if (!kIsWeb) {
        await Future.wait([
          _wifiDirectService.sendPacketP2P(packet),
          _bleService.broadcastPacket(packet),
        ]);
      } else {
        _webSimService.simulateIncomingPacket(packet);
      }

      return true;
    } catch (error) {
      _lastFileTransferError = 'File transfer failed: $error';
      return false;
    } finally {
      _inFlightFileKeys.remove(transferKey);
    }
  }

  // ============================================================
  // DOWNLOAD FILE
  // ============================================================

  Future<String?> downloadFile(
    String fileId,
    String fileName, {
    String? inlineBase64,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    // ----------------------------------------------------------
    // Try inline file first.
    // ----------------------------------------------------------

    if (inlineBase64 != null && inlineBase64.isNotEmpty) {
      final local = await _fileTransferService.writeInlineBase64(
        inlineBase64,
        fileName,
        fileId: fileId,
      );

      if (local != null) {
        return local;
      }
    }

    // ----------------------------------------------------------
    // Otherwise download from server.
    // ----------------------------------------------------------

    return _fileTransferService.download(
      fileId: fileId,
      fileName: fileName,
      onReceiveProgress: onReceiveProgress,
    );
  }

  // ============================================================
  // BROADCAST SOS
  // ============================================================

  Future<void> broadcastEmergencySos(MeshPacket packet) async {
    await _meshRouter.processIncomingPacket(packet);

    _deliveryStatusByPacketId[packet.packetId] = 'Sent to mesh';

    notifyListeners();

    try {
      if (!kIsWeb) {
        await Future.wait([
          _bleService.broadcastPacket(packet),
          _wifiDirectService.sendPacketP2P(packet),
        ]);
      } else {
        _webSimService.simulateIncomingPacket(packet);
      }
    } catch (_) {
      // SOS remains locally recorded.
    }
  }

  // ============================================================
  // ACK
  // ============================================================

  Future<void> _sendAcknowledgement(MeshPacket receivedPacket) async {
    if (receivedPacket.packetType == MeshPacketType.ack || kIsWeb) {
      return;
    }

    final ackPacket = MeshPacket(
      packetId:
          'ACK-${receivedPacket.packetId}-'
          '${DateTime.now().millisecondsSinceEpoch}',
      senderId: currentUserId,
      senderName: 'ResQ Node',
      receiverId: receivedPacket.packetId,
      content: 'ACK:${receivedPacket.packetId}',
      packetType: MeshPacketType.ack,
      ttl: 3,
    );

    try {
      await Future.wait([
        _bleService.broadcastPacket(ackPacket),
        _wifiDirectService.sendPacketP2P(ackPacket),
      ]);
    } catch (_) {
      // ACK transmission failed.
    }
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _packetSubscription?.cancel();

    _socketMessageSubscription?.cancel();

    _socketService.dispose();

    _meshRouter.dispose();

    _webSimService.stopSimulation();

    super.dispose();
  }
}
