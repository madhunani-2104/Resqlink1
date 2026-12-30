import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../providers/mesh_chat_provider.dart';
import '../models/chat_message.dart';

import '../../auth/providers/auth_provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/voice_recording_service.dart';
import '../../../core/services/file_access_service.dart';
import '../../../core/services/file_transfer_service.dart';
import '../../../core/services/runtime_permission_service.dart';
import '../../../core/utils/mesh_packet.dart';

import '../../calling/call_service.dart';

class ChatRoomScreen extends StatefulWidget {
  final String channelName;
  final String receiverId;

  const ChatRoomScreen({
    super.key,
    required this.channelName,
    required this.receiverId,
  });

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  // ============================================================
  // CONTROLLERS
  // ============================================================

  final TextEditingController _messageController = TextEditingController();

  // ============================================================
  // RECORDING
  // ============================================================

  Timer? _recordingTimer;

  bool _isRecording = false;

  bool _isStartingRecording = false;

  bool _stopRequested = false;

  bool _isStoppingVoiceRecording = false;

  Duration _recordingDuration = Duration.zero;
  bool _isSendingFile = false;
  double _uploadProgress = 0;

  // ============================================================
  // PLAYBACK & PICKERS
  // ============================================================

  String? _playingMessageId;
  bool _isPlaybackPaused = false;
  StreamSubscription<void>? _playbackCompleteSub;
  final ImagePicker _imagePicker = ImagePicker();
  final Map<String, Future<String?>> _attachmentDownloads = {};

  @override
  void initState() {
    super.initState();
    _playbackCompleteSub = VoiceRecordingService.onPlaybackComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _playingMessageId = null;
        _isPlaybackPaused = false;
      });
    });
  }

  // ============================================================
  // FORMAT DURATION
  // ============================================================

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');

    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  // ============================================================
  // START RECORDING
  // ============================================================

  Future<void> _startVoiceRecording() async {
    debugPrint('CHAT MIC: _startVoiceRecording CALLED');

    if (_isRecording || _isStartingRecording || _isSendingFile) {
      debugPrint('CHAT MIC: Already recording');
      return;
    }

    final permissionGranted = await RuntimePermissionService.request(
      context: context,
      permission: Permission.microphone,
      title: 'Microphone access',
      explanation: 'ResQLink needs microphone access to record and send a voice message.',
    );
    if (!permissionGranted || !mounted) {
      return;
    }

    _isStartingRecording = true;
    _stopRequested = false;

    debugPrint('CHAT MIC: Calling VoiceRecordingService.startRecording()');

    final path = await VoiceRecordingService.startRecording();

    _isStartingRecording = false;

    debugPrint('CHAT MIC: Recording path = $path');

    if (!mounted) {
      return;
    }

    if (path == null) {
      debugPrint('CHAT MIC: RECORDING FAILED - no path returned');

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not start recording. Check microphone access and try again.',
          ),
        ),
      );

      return;
    }

    if (_stopRequested) {
      await VoiceRecordingService.stopRecording();
      _stopRequested = false;
      return;
    }

    setState(() {
      _isRecording = true;
      _recordingDuration = Duration.zero;
    });

    debugPrint('CHAT MIC: RECORDING STARTED');

    _recordingTimer?.cancel();

    _recordingTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || !_isRecording) {
        return;
      }

      setState(() {
        _recordingDuration =
            VoiceRecordingService.getCurrentRecordingDuration();
      });
    });
  }

  // ============================================================
  // STOP RECORDING
  // ============================================================

  Future<void> _stopVoiceRecording({bool send = true}) async {
    debugPrint('CHAT MIC: _stopVoiceRecording CALLED - send=$send');

    if (_isStartingRecording) {
      _stopRequested = true;
      return;
    }

    if (!_isRecording) {
      debugPrint('CHAT MIC: Not currently recording');
      return;
    }

    if (_isStoppingVoiceRecording) {
      debugPrint('CHAT MIC: Stop already in progress');
      return;
    }

    _isStoppingVoiceRecording = true;

    _recordingTimer?.cancel();
    _recordingTimer = null;

    final duration = _recordingDuration;

    debugPrint(
      'CHAT MIC: Stopping after '
      '${duration.inMilliseconds}ms',
    );

    final path = await VoiceRecordingService.stopRecording(discard: !send);

    debugPrint('CHAT MIC: Recording stopped. path=$path');

    if (!mounted) {
      _isStoppingVoiceRecording = false;
      return;
    }

    setState(() {
      _isRecording = false;
    });

    // ----------------------------------------------------------
    // CANCEL
    // ----------------------------------------------------------

    if (!send) {
      debugPrint('CHAT MIC: Recording cancelled');

      setState(() {
        _recordingDuration = Duration.zero;
      });

      _isStoppingVoiceRecording = false;

      return;
    }

    // ----------------------------------------------------------
    // RECORDING FAILED
    // ----------------------------------------------------------

    if (path == null) {
      debugPrint('CHAT MIC: STOP FAILED');

      setState(() {
        _recordingDuration = Duration.zero;
      });

      _isStoppingVoiceRecording = false;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Voice recording failed.')));

      return;
    }

    // ----------------------------------------------------------
    // MINIMUM DURATION
    // ----------------------------------------------------------

    if (duration.inMilliseconds < 500) {
      debugPrint(
        'CHAT MIC: Recording too short: '
        '${duration.inMilliseconds}ms',
      );
      if (!kIsWeb) {
        try {
          final file = File(path);
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {}
      }

      setState(() {
        _recordingDuration = Duration.zero;
      });

      _isStoppingVoiceRecording = false;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please hold the microphone longer.')),
      );

      return;
    }

    // ----------------------------------------------------------
    // CREATE VOICE PAYLOAD
    // ----------------------------------------------------------

    debugPrint('CHAT MIC: Creating voice payload');

    final payload = await VoiceRecordingService.createVoiceMessagePayload(
      path,
      duration: duration,
    );

    if (!mounted) {
      _isStoppingVoiceRecording = false;
      return;
    }

    if (payload == null || payload.isEmpty) {
      debugPrint('CHAT MIC: PAYLOAD CREATION FAILED');

      setState(() {
        _recordingDuration = Duration.zero;
      });

      _isStoppingVoiceRecording = false;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not create voice message.')),
      );

      return;
    }

    debugPrint('CHAT MIC: Voice payload created');

    // ----------------------------------------------------------
    // PROVIDERS
    // ----------------------------------------------------------

    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    final chatProvider = Provider.of<MeshChatProvider>(context, listen: false);

    final user = authProvider.user;

    final senderId = user?.meshId ?? user?.id ?? chatProvider.currentUserId;

    final senderName = user?.name ?? 'Test User';

    // ----------------------------------------------------------
    // SEND
    // ----------------------------------------------------------

    bool success = false;

    try {
      debugPrint('CHAT MIC: Sending voice message');

      debugPrint('CHAT MIC: receiverId=${widget.receiverId}');

      setState(() {
        _isSendingFile = true;
        _uploadProgress = 0;
      });
      success = await chatProvider.sendVoiceMessage(
        senderId: senderId,
        senderName: senderName,
        voicePayload: payload,
        receiverId: widget.receiverId,
        recordingPath: path,
        onUploadProgress: (sent, total) {
          if (!mounted || total <= 0) {
            return;
          }
          setState(() {
            _uploadProgress = sent / total;
          });
        },
      );

      debugPrint('CHAT MIC: SEND RESULT = $success');
    } catch (e) {
      debugPrint('CHAT VOICE SEND ERROR: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSendingFile = false;
          _uploadProgress = 0;
        });
      }
    }

    if (!mounted) {
      _isStoppingVoiceRecording = false;
      return;
    }

    setState(() {
      _recordingDuration = Duration.zero;
    });

    _isStoppingVoiceRecording = false;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !success
              ? chatProvider.lastFileTransferError ??
                    'Voice message could not be sent.'
              : chatProvider.lastFileTransferError == null
              ? 'Voice message sent (${_formatDuration(duration)}).'
              : 'Voice message sent over mesh, but server delivery was not '
                    'confirmed: ${chatProvider.lastFileTransferError}',
        ),
      ),
    );
  }

  // ============================================================
  // SEND TEXT
  // ============================================================

  Future<void> _sendMessage() async {
    if (_isRecording || _isSendingFile) {
      return;
    }

    final text = _messageController.text.trim();

    if (text.isEmpty) {
      return;
    }

    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    final chatProvider = Provider.of<MeshChatProvider>(context, listen: false);

    final user = authProvider.user;

    final senderId = user?.meshId ?? user?.id ?? chatProvider.currentUserId;

    final senderName = user?.name ?? 'Test User';

    try {
      await chatProvider.sendMessage(
        senderId: senderId,
        senderName: senderName,
        text: text,
        receiverId: widget.receiverId,
      );

      if (!mounted) {
        return;
      }

      _messageController.clear();
    } catch (e) {
      debugPrint('CHAT TEXT SEND ERROR: $e');

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message could not be sent.')),
      );
    }
  }

  // ============================================================
  // SEND FILE
  // ============================================================

  Future<void> _sendFile() async {
    if (_isRecording || _isSendingFile) {
      return;
    }

    if (FileAccessService.isWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Web file attachments are deferred; chat messages remain available.',
          ),
        ),
      );
      return;
    }

    final picked = await FileAccessService.pickFile();

    if (!mounted || picked == null) {
      return;
    }

    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    final chatProvider = Provider.of<MeshChatProvider>(context, listen: false);

    final user = authProvider.user;

    final senderId = user?.meshId ?? user?.id ?? chatProvider.currentUserId;

    final senderName = user?.name ?? 'Test User';

    setState(() {
      _isSendingFile = true;
      _uploadProgress = 0;
    });

    bool success = false;
    try {
      success = await chatProvider.sendFile(
        senderId: senderId,
        senderName: senderName,
        path: picked.path,
        receiverId: widget.receiverId,
        fileName: picked.name,
        mimeType: picked.mimeType,
        fileSize: picked.size,
        onUploadProgress: (sent, total) {
          if (!mounted || total <= 0) {
            return;
          }
          setState(() {
            _uploadProgress = sent / total;
          });
        },
      );
    } catch (e) {
      debugPrint('FILE SEND ERROR: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSendingFile = false;
          _uploadProgress = 0;
        });
      }
    }

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? chatProvider.lastFileTransferError == null
                    ? 'File sent successfully.'
                    : 'File sent over mesh, but server delivery was not confirmed: '
                          '${chatProvider.lastFileTransferError}'
              : chatProvider.lastFileTransferError ?? 'File transfer failed.',
        ),
      ),
    );
  }

  // ============================================================
  // ATTACHMENT MENU & PHOTO SHARING
  // ============================================================

  void _showAttachmentOptions() {
    if (_isRecording || _isSendingFile) {
      return;
    }

    if (FileAccessService.isWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Web file attachments are deferred; chat messages remain available.',
          ),
        ),
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.darkSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(
                  Icons.photo_library_rounded,
                  color: Colors.white,
                ),
                title: const Text(
                  'Photo from Gallery',
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickAndSendImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.camera_alt_rounded,
                  color: Colors.white,
                ),
                title: const Text(
                  'Take Photo',
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickAndSendImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.insert_drive_file_rounded,
                  color: Colors.white,
                ),
                title: const Text(
                  'Document / File',
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _sendFile();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickAndSendImage(ImageSource source) async {
    if (_isRecording || _isSendingFile) {
      return;
    }

    try {
      if (source == ImageSource.camera) {
        final cameraGranted = await RuntimePermissionService.request(
          context: context,
          permission: Permission.camera,
          title: 'Camera access',
          explanation:
              'ResQLink needs camera access to take and send a photo.',
        );
        if (!cameraGranted || !mounted) {
          return;
        }
      }

      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (!mounted || picked == null) {
        return;
      }

      final file = File(picked.path);
      if (!await file.exists()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Selected image file could not be accessed.'),
            ),
          );
        }
        return;
      }

      final fileSize = await file.length();
      if (fileSize <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Selected image is empty.')),
          );
        }
        return;
      }

      if (fileSize > FileTransferService.maxUploadBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Image exceeds the 5 MB upload limit.'),
            ),
          );
        }
        return;
      }

      final fileName = picked.name.isNotEmpty
          ? picked.name
          : picked.path.split(RegExp(r'[/\\]')).last;
      final mimeType = FileTransferService.inferMimeType(
        fileName,
        picked.mimeType,
      );

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.darkSurface,
          title: const Text(
            'Send Photo',
            style: TextStyle(color: Colors.white),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  file,
                  width: 260,
                  height: 220,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$fileName (${_formatFileSize(fileSize)})',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Send'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) {
        return;
      }

      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final chatProvider = Provider.of<MeshChatProvider>(
        context,
        listen: false,
      );
      final user = authProvider.user;
      final senderId = user?.meshId ?? user?.id ?? chatProvider.currentUserId;
      final senderName = user?.name ?? 'Test User';

      setState(() {
        _isSendingFile = true;
        _uploadProgress = 0;
      });

      bool success = false;
      try {
        success = await chatProvider.sendFile(
          senderId: senderId,
          senderName: senderName,
          path: picked.path,
          receiverId: widget.receiverId,
          fileName: fileName,
          mimeType: mimeType,
          fileSize: fileSize,
          onUploadProgress: (sent, total) {
            if (!mounted || total <= 0) {
              return;
            }
            setState(() {
              _uploadProgress = sent / total;
            });
          },
        );
      } catch (e) {
        debugPrint('IMAGE SEND ERROR: $e');
      } finally {
        if (mounted) {
          setState(() {
            _isSendingFile = false;
            _uploadProgress = 0;
          });
        }
      }

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? chatProvider.lastFileTransferError == null
                      ? 'Photo sent successfully.'
                      : 'Photo sent over mesh, but server delivery was not confirmed: '
                            '${chatProvider.lastFileTransferError}'
                : chatProvider.lastFileTransferError ??
                      'Photo transfer failed.',
          ),
        ),
      );
    } catch (e) {
      debugPrint('IMAGE PICK ERROR: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to select photo. Please check permissions and try again.',
            ),
          ),
        );
      }
    }
  }

  // ============================================================
  // PLAY VOICE
  // ============================================================

  Future<void> _playVoice(String payload, String messageId) async {
    if (_playingMessageId == messageId) {
      if (_isPlaybackPaused) {
        await VoiceRecordingService.resumePlayback();
        if (mounted) {
          setState(() => _isPlaybackPaused = false);
        }
      } else {
        await VoiceRecordingService.pausePlayback();
        if (mounted) {
          setState(() => _isPlaybackPaused = true);
        }
      }
      return;
    }

    await VoiceRecordingService.stopPlayback();

    if (mounted) {
      setState(() {
        _playingMessageId = null;
        _isPlaybackPaused = false;
      });
    }

    final success = await VoiceRecordingService.playBase64(
      payload,
      playbackId: messageId,
    );

    if (!mounted) {
      return;
    }

    if (!success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to play voice message.')),
      );

      return;
    }

    setState(() {
      _playingMessageId = messageId;
      _isPlaybackPaused = false;
    });
  }

  Future<void> _startCall(
    CallProvider callProvider, {
    required CallType type,
  }) async {
    final microphoneGranted = await RuntimePermissionService.request(
      context: context,
      permission: Permission.microphone,
      title: 'Microphone access',
      explanation: 'Microphone access is needed to talk during the call.',
    );
    if (!microphoneGranted || !mounted) {
      return;
    }

    if (type == CallType.video) {
      final cameraGranted = await RuntimePermissionService.request(
        context: context,
        permission: Permission.camera,
        title: 'Camera access',
        explanation: 'Camera access is needed to start a video call.',
      );
      if (!cameraGranted || !mounted) {
        return;
      }
    }

    await callProvider.startCall(
      recipientId: widget.receiverId,
      recipientName: widget.channelName,
      type: type,
    );
  }

  // ============================================================
  // VOICE BUBBLE
  // ============================================================

  Widget _buildVoiceBubble({
    required ChatVoiceMessage voice,
    required String messageId,
  }) {
    final isPlaying = _playingMessageId == messageId && !_isPlaybackPaused;

    final duration = voice.durationMs > 0 ? voice.formattedDuration : 'Voice';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: () => _playVoice(voice.base64Audio, messageId),
            icon: Icon(
              isPlaying
                  ? Icons.pause_circle_filled_rounded
                  : Icons.play_circle_fill_rounded,
              color: Colors.white,
              size: 32,
            ),
          ),
          const Icon(Icons.mic_rounded, color: Colors.white70, size: 20),
          const SizedBox(width: 8),
          Text(
            duration,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // FILE SIZE
  // ============================================================

  String _formatFileSize(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }

    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }

    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }

    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  // ============================================================
  // FILE BUBBLE
  // ============================================================

  bool _isAudioAttachment(ChatAttachment attachment) {
    if (attachment.mimeType.startsWith('audio/')) return true;
    final lower = attachment.fileName.toLowerCase();
    return const [
      '.m4a',
      '.aac',
      '.mp3',
      '.wav',
      '.ogg',
      '.oga',
      '.opus',
      '.webm',
      '.3gp',
      '.amr',
    ].any(lower.endsWith);
  }

  bool _isImageAttachment(ChatAttachment attachment) {
    if (attachment.mimeType.startsWith('image/')) return true;
    final lower = attachment.fileName.toLowerCase();
    return const ['.jpg', '.jpeg', '.png', '.gif', '.webp'].any(lower.endsWith);
  }

  String _fileExtensionLabel(String fileName) {
    final idx = fileName.lastIndexOf('.');
    if (idx >= 0 && idx < fileName.length - 1) {
      return fileName.substring(idx + 1).toUpperCase();
    }
    return 'FILE';
  }

  void _openImageViewer(String path, ChatAttachment attachment) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.file(
                  File(path),
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => const Text(
                    'Unable to display image.',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ),
            Positioned(
              left: 12,
              right: 56,
              bottom: 12,
              child: Text(
                attachment.fileName,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileBubble(ChatAttachment attachment) {
    if (_isAudioAttachment(attachment)) {
      final isPlaying =
          _playingMessageId == attachment.fileId && !_isPlaybackPaused;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: () => _playAudioAttachment(attachment),
            icon: Icon(
              isPlaying
                  ? Icons.pause_circle_filled_rounded
                  : Icons.play_circle_fill_rounded,
              color: Colors.white,
              size: 32,
            ),
          ),
          const Icon(Icons.audiotrack_rounded, color: Colors.white70),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  attachment.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white),
                ),
                if (attachment.fileSize > 0)
                  Text(
                    _formatFileSize(attachment.fileSize),
                    style: const TextStyle(color: Colors.white70, fontSize: 10),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    if (_isImageAttachment(attachment) && !kIsWeb) {
      return FutureBuilder<String?>(
        future: _downloadAttachment(attachment),
        builder: (context, snapshot) {
          final path = snapshot.data;
          if (path == null) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              );
            }
            return TextButton.icon(
              onPressed: () {
                setState(() {
                  _attachmentDownloads.remove(attachment.fileId);
                });
                _openAttachment(attachment);
              },
              icon: const Icon(Icons.broken_image_outlined),
              label: const Text('Preview unavailable - tap to retry'),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => _openImageViewer(path, attachment),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.file(
                    File(path),
                    width: 240,
                    height: 180,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => const Text(
                      'Image preview unavailable.',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                attachment.fileName,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          );
        },
      );
    }

    final extLabel = _fileExtensionLabel(attachment.fileName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.insert_drive_file_rounded, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                attachment.fileName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          '$extLabel • ${_formatFileSize(attachment.fileSize)}',
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
        const SizedBox(height: 5),
        OutlinedButton.icon(
          onPressed: () => _openAttachment(attachment),
          icon: const Icon(Icons.open_in_new, size: 16),
          label: const Text('Open file'),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
        ),
      ],
    );
  }

  // ============================================================
  // OPEN FILE
  // ============================================================

  Future<void> _openAttachment(ChatAttachment attachment) async {
    final chatProvider = Provider.of<MeshChatProvider>(context, listen: false);
    final path = await _downloadAttachment(attachment);

    if (!mounted) {
      return;
    }

    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            chatProvider.lastDownloadError ?? 'Unable to download this file.',
          ),
        ),
      );

      return;
    }

    final opened = await FileAccessService.openFile(path, attachment.mimeType);

    if (!mounted || opened) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('The file was downloaded but could not be opened.'),
      ),
    );
  }

  Future<String?> _downloadAttachment(ChatAttachment attachment) {
    return _attachmentDownloads.putIfAbsent(attachment.fileId, () async {
      final chatProvider = Provider.of<MeshChatProvider>(
        context,
        listen: false,
      );
      final path = await chatProvider.downloadFile(
        attachment.fileId,
        attachment.fileName,
        inlineBase64: attachment.inlineBase64,
      );
      if (path == null) {
        _attachmentDownloads.remove(attachment.fileId);
      }
      return path;
    });
  }

  Future<void> _playAudioAttachment(ChatAttachment attachment) async {
    final playbackId = attachment.fileId;
    if (_playingMessageId == playbackId) {
      if (_isPlaybackPaused) {
        await VoiceRecordingService.resumePlayback();
        if (mounted) {
          setState(() => _isPlaybackPaused = false);
        }
      } else {
        await VoiceRecordingService.pausePlayback();
        if (mounted) {
          setState(() => _isPlaybackPaused = true);
        }
      }
      return;
    }

    final path = await _downloadAttachment(attachment);
    if (path == null || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to download this audio file.')),
        );
      }
      return;
    }

    final played = await VoiceRecordingService.playFile(
      path,
      mimeType: FileTransferService.inferMimeType(
        attachment.fileName,
        attachment.mimeType,
      ),
    );
    if (mounted) {
      setState(() {
        _playingMessageId = played ? playbackId : null;
        _isPlaybackPaused = false;
      });
      if (!played) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to play this audio file.')),
        );
      }
    }
  }

  // ============================================================
  // RECORDING BAR
  // ============================================================

  Widget _buildRecordingBar() {
    if (!_isRecording) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppColors.primary.withOpacity(0.12),
      child: Row(
        children: [
          const Icon(
            Icons.fiber_manual_record,
            color: AppColors.primary,
            size: 14,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Recording '
              '${_formatDuration(_recordingDuration)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          TextButton(
            onPressed: () => _stopVoiceRecording(send: false),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // MESSAGE FILTER
  // ============================================================

  List<ChatMessage> _getVisibleMessages(
    MeshChatProvider chatProvider,
    String currentId,
  ) {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final currentIds = <String>{
      currentId,
      chatProvider.currentUserId,
      if (authProvider.user?.id != null) authProvider.user!.id,
      if (authProvider.user?.meshId != null) authProvider.user!.meshId,
    };

    final messages = chatProvider.messages.where((msg) {
      if (widget.receiverId == 'BROADCAST' ||
          widget.receiverId == 'RESPONDERS_OPS') {
        return msg.receiverId == widget.receiverId;
      }

      final sentByMe =
          currentIds.contains(msg.senderId) &&
          msg.receiverId == widget.receiverId;

      final receivedFromUser =
          msg.senderId == widget.receiverId &&
          currentIds.contains(msg.receiverId);

      return sentByMe || receivedFromUser;
    }).toList();

    messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    return messages;
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final chatProvider = Provider.of<MeshChatProvider>(context);

    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    final currentId =
        authProvider.user?.meshId ??
        authProvider.user?.id ??
        chatProvider.currentUserId;

    final messages = _getVisibleMessages(chatProvider, currentId);

    final isBroadcast =
        widget.receiverId == 'BROADCAST' ||
        widget.receiverId == 'RESPONDERS_OPS';

    final callProvider = Provider.of<CallProvider>(context, listen: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.channelName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: isBroadcast
            ? null
            : [
                IconButton(
                  icon: const Icon(Icons.call_rounded),
                  onPressed: () =>
                      _startCall(callProvider, type: CallType.audio),
                ),
                IconButton(
                  icon: const Icon(Icons.videocam_rounded),
                  onPressed: () =>
                      _startCall(callProvider, type: CallType.video),
                ),
              ],
      ),
      body: Column(
        children: [
          if (_isSendingFile)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: LinearProgressIndicator(
                value: _uploadProgress > 0 && _uploadProgress < 1
                    ? _uploadProgress
                    : null,
              ),
            ),
          // ======================================================
          // MESSAGES
          // ======================================================

          Expanded(
            child: messages.isEmpty
                ? const Center(
                    child: Text(
                      'No messages yet.',
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[index];

                      final isMyMsg = msg.isMe || msg.senderId == currentId;

                      final isSos = msg.packetType == MeshPacketType.sosBeacon;

                      final status =
                          chatProvider.deliveryStatusByPacketId[msg.packetId] ??
                          'Queued';

                      return Align(
                        alignment: isMyMsg
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.78,
                          ),
                          decoration: BoxDecoration(
                            color: isSos
                                ? AppColors.primary.withOpacity(0.9)
                                : isMyMsg
                                ? AppColors.secondary
                                : AppColors.darkCard,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                msg.senderName,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white70,
                                ),
                              ),
                              const SizedBox(height: 5),

                              if (msg.attachment != null)
                                _buildFileBubble(msg.attachment!)
                              else if (msg.voiceMessage != null)
                                _buildVoiceBubble(
                                  voice: msg.voiceMessage!,
                                  messageId: msg.packetId,
                                )
                              else
                                Text(
                                  msg.content,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                  ),
                                ),

                              const SizedBox(height: 5),

                              Row(
                                children: [
                                  const Icon(
                                    Icons.cell_tower,
                                    size: 11,
                                    color: Colors.white54,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      isMyMsg
                                          ? '$status • Hops: ${msg.hopCount}'
                                          : 'Hops: ${msg.hopCount}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // ======================================================
          // RECORDING BAR
          // ======================================================
          _buildRecordingBar(),

          // ======================================================
          // INPUT BAR
          // ======================================================
          Container(
            padding: const EdgeInsets.all(12),
            color: AppColors.darkSurface,
            child: Row(
              children: [
                // =================================================
                // VOICE BUTTON
                // =================================================

                GestureDetector(
                  behavior: HitTestBehavior.opaque,

                  onTap: () {
                    if (_isRecording) {
                      _stopVoiceRecording();
                    } else {
                      _startVoiceRecording();
                    }
                  },

                  child: Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _isRecording
                          ? AppColors.primary
                          : AppColors.darkCard,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _isRecording ? Icons.mic_rounded : Icons.mic_none_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),

                const SizedBox(width: 8),

                // =================================================
                // TEXT FIELD
                // =================================================
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    enabled: !_isRecording,
                    textInputAction: TextInputAction.send,
                    decoration: InputDecoration(
                      hintText: _isRecording
                          ? 'Recording...'
                          : 'Type mesh message...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: AppColors.darkCard,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),

                const SizedBox(width: 8),

                // =================================================
                // FILE
                // =================================================
                CircleAvatar(
                  backgroundColor: AppColors.darkCard,
                  child: IconButton(
                    icon: _isSendingFile
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.attach_file_rounded,
                            color: Colors.white,
                          ),
                    onPressed: _isRecording || _isSendingFile
                        ? null
                        : _showAttachmentOptions,
                  ),
                ),

                const SizedBox(width: 8),

                // =================================================
                // SEND
                // =================================================
                CircleAvatar(
                  backgroundColor: AppColors.primary,
                  child: IconButton(
                    icon: const Icon(Icons.send_rounded, color: Colors.white),
                    onPressed: _isRecording ? null : _sendMessage,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _playbackCompleteSub?.cancel();
    _recordingTimer?.cancel();

    if (_isRecording) {
      VoiceRecordingService.stopRecording(discard: true);
    }

    _messageController.dispose();

    VoiceRecordingService.stopPlayback();

    super.dispose();
  }
}
