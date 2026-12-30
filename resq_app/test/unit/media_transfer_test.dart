import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:resq_link/core/services/file_transfer_service.dart';
import 'package:resq_link/core/services/voice_recording_service.dart';
import 'package:resq_link/core/utils/mesh_packet.dart';
import 'package:resq_link/features/mesh_chat/models/chat_message.dart';

void main() {
  group('FileTransferService.inferMimeType', () {
    test('resolves common document, image, and audio extensions', () {
      expect(FileTransferService.inferMimeType('doc.pdf'), 'application/pdf');
      expect(
        FileTransferService.inferMimeType('report.docx', 'application/octet-stream'),
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      expect(
        FileTransferService.inferMimeType('sheet.xlsx', 'application/octet-stream'),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      expect(
        FileTransferService.inferMimeType('archive.zip', 'application/octet-stream'),
        'application/zip',
      );
      expect(FileTransferService.inferMimeType('photo.jpg', 'image/jpg'), 'image/jpeg');
      expect(FileTransferService.inferMimeType('photo.png'), 'image/png');
      expect(FileTransferService.inferMimeType('voice.m4a', 'audio/m4a'), 'audio/mp4');
      expect(FileTransferService.inferMimeType('notes.txt'), 'text/plain');
    });
  });

  group('ChatMessage attachment and voice parsing', () {
    test('parses FILE_ATTACHMENT metadata for image, file, and audio', () {
      final metadata = {
        'fileId': 'abc-123.pdf',
        'fileName': 'rescue_plan.pdf',
        'mimeType': 'application/pdf',
        'fileSize': 2048,
        'downloadPath': '/api/mesh/files/abc-123.pdf',
      };
      final packet = MeshPacket(
        packetId: 'FILE-1',
        senderId: 'MESH-1',
        senderName: 'Responder',
        receiverId: 'BROADCAST',
        content: 'FILE_ATTACHMENT:${jsonEncode(metadata)}',
      );

      final message = ChatMessage.fromMeshPacket(packet, 'MESH-1');
      expect(message.isFile, isTrue);
      expect(message.isMe, isTrue);
      expect(message.attachment?.fileId, 'abc-123.pdf');
      expect(message.attachment?.fileName, 'rescue_plan.pdf');
      expect(message.attachment?.mimeType, 'application/pdf');
      expect(message.attachment?.fileSize, 2048);
    });

    test('parses VOICE_MESSAGE_BASE64 payload', () {
      final voiceJson = jsonEncode({
        'version': 1,
        'mimeType': 'audio/mp4',
        'durationMs': 4200,
        'audio': base64Encode([1, 2, 3, 4]),
      });
      final encoded = base64Encode(utf8.encode(voiceJson));
      final packet = MeshPacket(
        packetId: 'VOICE-1',
        senderId: 'MESH-2',
        senderName: 'Victim',
        receiverId: 'BROADCAST',
        content: 'VOICE_MESSAGE_BASE64:$encoded',
      );

      final message = ChatMessage.fromMeshPacket(packet, 'MESH-1');
      expect(message.isVoice, isTrue);
      expect(message.isMe, isFalse);
      expect(message.voiceMessage?.durationMs, 4200);
      expect(message.voiceMessage?.formattedDuration, '00:04');
    });

    test('formats voice recording duration', () {
      expect(
        VoiceRecordingService.formatDuration(const Duration(minutes: 1, seconds: 5)),
        '01:05',
      );
    });
  });
}
