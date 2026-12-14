import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Saves and shares generated files using the device's own file picker and
/// share sheet. No network is involved.
class FileDeliveryService {
  FileDeliveryService._();

  static Future<bool> saveBytes({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? dialogTitle,
  }) async {
    try {
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: mimeType,
        dialogTitle: dialogTitle ?? 'Save $fileName',
      );
      return uri != null;
    } catch (error) {
      debugPrint('Save file failed: $error');
      rethrow;
    }
  }

  static Future<String> writeToExports(
    Uint8List bytes,
    String fileName,
  ) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'exports'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final safeName = fileName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    final file = File(p.join(dir.path, safeName));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static Future<void> shareFile({
    required String path,
    String? subject,
    String? text,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        subject: subject,
        text: text,
      ),
    );
  }

  static Future<void> shareText({
    required String text,
    String? subject,
  }) async {
    await SharePlus.instance.share(
      ShareParams(text: text, subject: subject),
    );
  }
}
