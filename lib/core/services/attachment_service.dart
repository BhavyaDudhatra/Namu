import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../shared/models/ledger_transaction.dart';
import '../constants/app_constants.dart';

/// Copies picked receipts into app-private storage and manages their files.
class AttachmentService {
  AttachmentService._();

  static final AttachmentService instance = AttachmentService._();

  Future<Directory> rootDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, AppConstants.attachmentsFolder));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String> ensureSubdirectory(String name) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, name));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  /// Copies [sourcePath] into the attachments folder and returns the pending
  /// attachment record (with `transactionId = 0` until it is saved).
  Future<TransactionAttachment?> importFile({
    required String sourcePath,
    String? originalName,
  }) async {
    try {
      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final dir = await rootDirectory();
      final baseName = _sanitize(originalName ?? p.basename(sourcePath));
      final unique = '${DateTime.now().microsecondsSinceEpoch}_$baseName';
      final destination = File(p.join(dir.path, unique));
      await source.copy(destination.path);
      return TransactionAttachment(
        transactionId: 0,
        filePath: destination.path,
        fileType: fileTypeForName(baseName),
        fileName: baseName,
        createdAt: DateTime.now(),
      );
    } catch (error) {
      debugPrint('Attachment import failed: $error');
      return null;
    }
  }

  Future<void> deleteFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('Attachment delete failed: $error');
    }
  }

  Future<void> deleteAllFiles() async {
    try {
      final dir = await rootDirectory();
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          if (entity is File) {
            await entity.delete();
          }
        }
      }
    } catch (error) {
      debugPrint('Attachment cleanup failed: $error');
    }
  }

  Future<Uint8List?> readFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (error) {
      debugPrint('Attachment read failed: $error');
      return null;
    }
  }

  /// Used during restore. Any path collisions are made unique.
  Future<String> writeRestoredFile(String fileName, Uint8List bytes) async {
    final dir = await rootDirectory();
    final safeName = _sanitize(fileName);
    var destination = File(p.join(dir.path, safeName));
    if (await destination.exists()) {
      destination = File(
        p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}_$safeName'),
      );
    }
    await destination.writeAsBytes(bytes, flush: true);
    return destination.path;
  }

  static String mimeTypeForName(String name) {
    final extension = p.extension(name).toLowerCase();
    return switch (extension) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      '.heic' => 'image/heic',
      '.bmp' => 'image/bmp',
      '.pdf' => 'application/pdf',
      '.txt' => 'text/plain',
      '.doc' => 'application/msword',
      '.docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.xls' => 'application/vnd.ms-excel',
      '.xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      _ => 'application/octet-stream',
    };
  }

  static String fileTypeForName(String name) {
    final extension = p.extension(name).toLowerCase();
    const imageExtensions = {
      '.jpg',
      '.jpeg',
      '.png',
      '.webp',
      '.gif',
      '.heic',
      '.bmp',
    };
    return imageExtensions.contains(extension) ? 'image' : 'document';
  }

  static String _sanitize(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .trim();
    if (cleaned.isEmpty) return 'attachment';
    return cleaned.length > 120
        ? cleaned.substring(cleaned.length - 120)
        : cleaned;
  }
}
