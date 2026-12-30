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

  String? get lastUploadError =>
      'File upload is not supported on this platform.';
  String? get lastDownloadError =>
      'File download is not supported on this platform.';

  static String inferMimeType(String fileName, [String? providedMimeType]) =>
      providedMimeType ?? 'application/octet-stream';

  Future<FileUploadResult?> upload({
    required String path,
    required String receiverId,
    String? fileName,
    String? mimeType,
    void Function(int sent, int total)? onSendProgress,
  }) async => null;
  Future<String?> download({
    required String fileId,
    required String fileName,
    void Function(int received, int total)? onReceiveProgress,
  }) async => null;
  Future<String?> readInlineBase64(String path, {int maxBytes = 65536}) async =>
      null;
  Future<String?> writeInlineBase64(
    String base64Data,
    String fileName, {
    String? fileId,
  }) async => null;
}
