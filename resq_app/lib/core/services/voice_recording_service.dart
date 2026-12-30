import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:audioplayers/audioplayers.dart';
import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class VoiceRecordingService {
  static final AudioRecorder _recorder = AudioRecorder();
  static final AudioPlayer _player = AudioPlayer();

  static bool _isRecording = false;
  static bool _isPlaying = false;
  static bool _isPaused = false;
  static DateTime? _recordingStartedAt;
  static StreamSubscription<void>? _playerCompleteSub;
  static final StreamController<void> _playbackCompleteController =
      StreamController<void>.broadcast();

  static bool get isRecording => _isRecording;
  static bool get isPlaying => _isPlaying;
  static bool get isPaused => _isPaused;
  static Stream<void> get onPlaybackComplete {
    _ensurePlayerListener();
    return _playbackCompleteController.stream;
  }

  static void _ensurePlayerListener() {
    _playerCompleteSub ??= _player.onPlayerComplete.listen((_) {
      _isPlaying = false;
      _isPaused = false;
      if (!_playbackCompleteController.isClosed) {
        _playbackCompleteController.add(null);
      }
    });
  }

  static String get recordingMimeType => kIsWeb ? 'audio/webm' : 'audio/mp4';

  static Duration getCurrentRecordingDuration() {
    if (!_isRecording || _recordingStartedAt == null) {
      return Duration.zero;
    }

    return DateTime.now().difference(_recordingStartedAt!);
  }

  static Duration get recordingDuration {
    return getCurrentRecordingDuration();
  }

  static String formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');

    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  // ============================================================
  // START RECORDING
  // ============================================================

  static Future<String?> startRecording() async {
    try {
      if (_isRecording) {
        return null;
      }

      final permission = await _recorder.hasPermission();

      if (!permission) {
        return null;
      }

      const config = RecordConfig(
        encoder: kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 44100,
        numChannels: 1,
      );
      late final String recordingPath;
      if (kIsWeb) {
        await _recorder.start(config, path: '');
        recordingPath = 'web-recording';
      } else {
        final directory = await getTemporaryDirectory();
        recordingPath =
            '${directory.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(config, path: recordingPath);
      }

      _recordingStartedAt = DateTime.now();
      _isRecording = true;

      return recordingPath;
    } catch (e) {
      _isRecording = false;
      _recordingStartedAt = null;

      print('VOICE START ERROR: $e');

      return null;
    }
  }

  // ============================================================
  // STOP RECORDING
  // ============================================================

  static Future<String?> stopRecording({bool discard = false}) async {
    try {
      if (!_isRecording) {
        return null;
      }

      final path = await _recorder.stop();

      _isRecording = false;
      _recordingStartedAt = null;

      if (path == null || path.isEmpty) {
        return null;
      }

      if (discard) {
        if (!kIsWeb) {
          try {
            final file = io.File(path);
            if (await file.exists()) {
              await file.delete();
            }
          } catch (_) {}
        }
        return null;
      }

      final bytes = await XFile(path).readAsBytes();
      if (bytes.isEmpty) {
        return null;
      }

      debugPrint('VOICE SAVED: $path (${bytes.length} bytes)');

      return path;
    } catch (e) {
      _isRecording = false;
      _recordingStartedAt = null;

      debugPrint('VOICE STOP ERROR: $e');

      return null;
    }
  }

  // ============================================================
  // CREATE VOICE MESSAGE PAYLOAD
  //
  // duration is optional.
  //
  // ChatRoomScreen passes the duration captured by its timer.
  // SOS can call this without duration if necessary.
  // ============================================================

  static Future<String?> createVoiceMessagePayload(
    String path, {
    Duration? duration,
  }) async {
    try {
      final bytes = await XFile(path).readAsBytes();

      if (bytes.isEmpty) {
        return null;
      }

      final actualDuration = duration ?? Duration.zero;

      final payload = {
        'version': 1,
        'mimeType': recordingMimeType,
        'fileName': kIsWeb
            ? 'voice_message.webm'
            : path.split(RegExp(r'[/\\]')).last,
        'durationMs': actualDuration.inMilliseconds,
        'audio': base64Encode(bytes),
      };

      final jsonString = jsonEncode(payload);

      return base64Encode(utf8.encode(jsonString));
    } catch (e) {
      print('VOICE PAYLOAD ERROR: $e');

      return null;
    }
  }

  // ============================================================
  // READ RAW BASE64
  // ============================================================

  static Future<String?> readRecordingBase64(String path) async {
    try {
      final bytes = await XFile(path).readAsBytes();

      if (bytes.isEmpty) {
        return null;
      }

      return base64Encode(bytes);
    } catch (e) {
      print('VOICE BASE64 ERROR: $e');

      return null;
    }
  }

  // ============================================================
  // PLAY VOICE PAYLOAD
  //
  // Supports:
  //
  // 1. New format:
  //    base64(JSON)
  //
  // 2. JSON containing base64 audio
  //
  // 3. Old raw audio base64
  // ============================================================

  static Future<bool> playBase64(String payload, {String? playbackId}) async {
    try {
      if (payload.trim().isEmpty) {
        return false;
      }

      Uint8List audioBytes;
      var mimeType = 'audio/mp4';

      // ----------------------------------------------------------
      // Try new JSON payload
      // ----------------------------------------------------------

      try {
        final decodedJson = utf8.decode(
          base64Decode(payload),
          allowMalformed: true,
        );

        final data = jsonDecode(decodedJson);

        if (data is Map && data['audio'] != null) {
          audioBytes = base64Decode(data['audio'].toString());
          final payloadMimeType = data['mimeType']?.toString().trim();
          if (payloadMimeType != null && payloadMimeType.isNotEmpty) {
            mimeType = payloadMimeType;
          }
        } else {
          audioBytes = base64Decode(payload);
        }
      } catch (_) {
        // --------------------------------------------------------
        // Backward compatibility with raw audio base64.
        // --------------------------------------------------------

        audioBytes = base64Decode(payload);
      }

      if (audioBytes.isEmpty) {
        return false;
      }

      _ensurePlayerListener();
      await _player.stop();
      _isPlaying = true;
      _isPaused = false;

      await _player.play(BytesSource(audioBytes, mimeType: mimeType));

      return true;
    } catch (e) {
      _isPlaying = false;
      _isPaused = false;
      debugPrint('VOICE PLAY ERROR: $e');

      return false;
    }
  }

  // ============================================================
  // PLAY LOCAL FILE
  // ============================================================

  static Future<bool> playFile(String path, {String? mimeType}) async {
    try {
      _ensurePlayerListener();
      await _player.stop();

      if (!kIsWeb) {
        final file = io.File(path);
        if (!await file.exists() || await file.length() == 0) {
          _isPlaying = false;
          _isPaused = false;
          return false;
        }
        _isPlaying = true;
        _isPaused = false;
        await _player.play(
          DeviceFileSource(path, mimeType: mimeType ?? recordingMimeType),
        );
        return true;
      }

      final audioBytes = await XFile(path).readAsBytes();
      if (audioBytes.isEmpty) {
        _isPlaying = false;
        _isPaused = false;
        return false;
      }

      _isPlaying = true;
      _isPaused = false;
      await _player.play(
        BytesSource(audioBytes, mimeType: mimeType ?? recordingMimeType),
      );

      return true;
    } catch (e) {
      _isPlaying = false;
      _isPaused = false;
      debugPrint('VOICE FILE PLAY ERROR: $e');

      return false;
    }
  }

  static Future<void> pausePlayback() async {
    try {
      await _player.pause();
      _isPlaying = false;
      _isPaused = true;
    } catch (_) {}
  }

  static Future<void> resumePlayback() async {
    try {
      await _player.resume();
      _isPlaying = true;
      _isPaused = false;
    } catch (_) {}
  }

  // ============================================================
  // STOP PLAYBACK
  // ============================================================

  static Future<void> stopPlayback() async {
    try {
      await _player.stop();
    } catch (_) {}
    _isPlaying = false;
    _isPaused = false;
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  static Future<void> dispose() async {
    try {
      await _recorder.dispose();
    } catch (_) {}

    try {
      await _player.dispose();
    } catch (_) {}
  }
}
