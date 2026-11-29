import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool saveTextFile({required String fileName, required String content}) {
  final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  if (safeName.isEmpty || safeName == '.' || safeName == '..') return false;

  final mimeType = safeName.toLowerCase().endsWith('.json')
      ? 'application/json;charset=utf-8'
      : safeName.toLowerCase().endsWith('.csv')
      ? 'text/csv;charset=utf-8'
      : 'text/plain;charset=utf-8';
  final blob = web.Blob(
    <JSAny>[content.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = safeName;
  final body = web.document.body;
  if (body == null) {
    web.URL.revokeObjectURL(url);
    return false;
  }

  body.append(anchor);
  anchor.click();
  anchor.remove();
  unawaited(
    Future<void>.delayed(
      const Duration(seconds: 1),
      () => web.URL.revokeObjectURL(url),
    ),
  );
  return true;
}
