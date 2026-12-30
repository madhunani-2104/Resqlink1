import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../network/dio_client.dart';
import '../constants/api_endpoints.dart';
import '../utils/logger.dart';

class FileUploadResult {
  final String fileId;
  final String name;
  final String mimeType;
  final int size;
  final String downloadPath;

  const FileUploadResult({
    required this.fileId,
    required this.name,
    required this.mimeType,
    required this.size,
    required this.downloadPath,
  });
}

class FileTransferService {
  static const int maxUploadBytes = 5000000;

  final DioClient _dioClient = DioClient();

  String? lastUploadError;
  String? lastDownloadError;

  static const Map<String, String> _extensionMimeMap = {
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.png': 'image/png',
    '.gif': 'image/gif',
    '.webp': 'image/webp',
    '.pdf': 'application/pdf',
    '.txt': 'text/plain',
    '.csv': 'text/csv',
    '.zip': 'application/zip',
    '.doc': 'application/msword',
    '.docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.xls': 'application/vnd.ms-excel',
    '.xlsx':
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '.ppt': 'application/vnd.ms-powerpoint',
    '.pptx':
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    '.m4a': 'audio/mp4',
    '.aac': 'audio/aac',
    '.mp3': 'audio/mpeg',
    '.wav': 'audio/wav',
    '.ogg': 'audio/ogg',
    '.oga': 'audio/ogg',
    '.opus': 'audio/opus',
    '.webm': 'audio/webm',
    '.3gp': 'audio/3gpp',
    '.amr': 'audio/amr',
  };

  static String inferMimeType(String fileName, [String? providedMimeType]) {
    final trimmed = providedMimeType?.trim().toLowerCase() ?? '';
    if (trimmed.isNotEmpty && trimmed != 'application/octet-stream') {
      if (trimmed == 'image/jpg') return 'image/jpeg';
      if (trimmed == 'audio/m4a') return 'audio/mp4';
      if (trimmed == 'application/x-zip-compressed') return 'application/zip';
      return trimmed;
    }

    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex >= 0 && dotIndex < fileName.length - 1) {
      final ext = fileName.substring(dotIndex).toLowerCase();
      final mapped = _extensionMimeMap[ext];
      if (mapped != null) {
        return mapped;
      }
    }
    return 'application/octet-stream';
  }

  Future<FileUploadResult?> upload({
    required String path,
    required String receiverId,
    String? fileName,
    String? mimeType,
    ProgressCallback? onSendProgress,
  }) async {
    lastUploadError = null;
    try {
      final file = File(path);
      if (!await file.exists()) {
        lastUploadError = 'The selected file is no longer available.';
        return null;
      }

      final fileSize = await file.length();
      if (fileSize <= 0) {
        lastUploadError = 'The selected file is empty.';
        return null;
      }
      if (fileSize > maxUploadBytes) {
        lastUploadError = 'The file exceeds the 5 MB upload limit.';
        return null;
      }

      final effectiveName =
          (fileName != null && fileName.trim().isNotEmpty)
              ? fileName.trim()
              : path.split(RegExp(r'[/\\]')).last;
      final effectiveMime = inferMimeType(effectiveName, mimeType);

      final response = await _dioClient.instance.post(
        ApiEndpoints.uploadMeshFile,
        data: FormData.fromMap({
          'receiverId': receiverId,
          'file': await MultipartFile.fromFile(
            path,
            filename: effectiveName,
            contentType: DioMediaType.parse(effectiveMime),
          ),
        }),
        onSendProgress: onSendProgress,
      );

      final responseData = response.data;
      if (response.statusCode == null ||
          response.statusCode! < 200 ||
          response.statusCode! >= 300 ||
          responseData is! Map ||
          responseData['success'] != true ||
          responseData['data'] is! Map) {
        lastUploadError = responseData is Map
            ? responseData['message']?.toString()
            : null;
        lastUploadError ??= 'The server did not confirm the file upload.';
        return null;
      }
      final data = Map<String, dynamic>.from(responseData['data'] as Map);
      final fileId = data['fileId']?.toString() ?? '';
      final downloadPath = data['downloadPath']?.toString() ?? '';
      if (fileId.isEmpty || downloadPath.isEmpty) {
        lastUploadError = 'The server returned incomplete file information.';
        return null;
      }
      return FileUploadResult(
        fileId: fileId,
        name:
            data['name']?.toString() ?? path.split(Platform.pathSeparator).last,
        mimeType: data['mimeType']?.toString() ?? 'application/octet-stream',
        size: (data['size'] as num?)?.toInt() ?? await file.length(),
        downloadPath: downloadPath,
      );
    } on DioException catch (e) {
      lastUploadError = _dioClient.getErrorMessage(e);
      AppLogger.warning(
        'File upload failed: $lastUploadError',
        'FileTransferService',
      );
      return null;
    } catch (e) {
      lastUploadError = 'File upload failed: $e';
      AppLogger.warning(lastUploadError!, 'FileTransferService');
      return null;
    }
  }

  Future<String?> readInlineBase64(String path, {int maxBytes = 65536}) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final size = await file.length();
      if (size > maxBytes) return null;
      return base64Encode(await file.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  Future<String?> writeInlineBase64(
    String base64Data,
    String fileName, {
    String? fileId,
  }) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final cacheDir = Directory('${directory.path}/resq_files');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final safeId = (fileId ?? '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final targetName = safeId.isNotEmpty ? '${safeId}_$safeName' : safeName;
      final output = File('${cacheDir.path}/$targetName');
      if (await output.exists() && await output.length() > 0) {
        return output.path;
      }
      await output.writeAsBytes(base64Decode(base64Data));
      return output.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> download({
    required String fileId,
    required String fileName,
    ProgressCallback? onReceiveProgress,
  }) async {
    lastDownloadError = null;
    File? partFile;
    try {
      final directory = await getApplicationDocumentsDirectory();
      final cacheDir = Directory('${directory.path}/resq_files');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final safeId = fileId.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final output = File('${cacheDir.path}/${safeId}_$safeName');

      if (await output.exists() && await output.length() > 0) {
        return output.path;
      }

      partFile = File('${output.path}.part');
      if (await partFile.exists()) {
        await partFile.delete();
      }

      final response = await _dioClient.instance.download(
        ApiEndpoints.downloadMeshFile(fileId),
        partFile.path,
        onReceiveProgress: onReceiveProgress,
      );

      final statusCode = response.statusCode ?? 0;
      if (statusCode < 200 || statusCode >= 300) {
        lastDownloadError = 'Server returned HTTP $statusCode.';
        if (await partFile.exists()) {
          await partFile.delete();
        }
        return null;
      }

      if (!await partFile.exists() || await partFile.length() == 0) {
        lastDownloadError = 'Downloaded file is empty.';
        if (await partFile.exists()) {
          await partFile.delete();
        }
        return null;
      }

      if (await output.exists()) {
        await output.delete();
      }
      await partFile.rename(output.path);
      return output.path;
    } on DioException catch (e) {
      lastDownloadError = _dioClient.getErrorMessage(e);
      AppLogger.warning(
        'File download failed: $lastDownloadError',
        'FileTransferService',
      );
      if (partFile != null && await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      return null;
    } catch (e) {
      lastDownloadError = 'File download failed: $e';
      AppLogger.warning(lastDownloadError!, 'FileTransferService');
      if (partFile != null && await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      return null;
    }
  }
}
