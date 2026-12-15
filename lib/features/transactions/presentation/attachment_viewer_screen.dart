import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/services/attachment_service.dart';
import '../../../core/services/file_delivery_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/widgets/common.dart';

/// Full-screen viewer for one transaction's attachments.
///
/// Images can be pinch-zoomed and paged with the previous/next controls.
/// Documents cannot be rendered offline without an external app, so they are
/// offered through the system share/save sheets instead of pretending to open
/// inline. Missing or unreadable files degrade to a clear error state.
class AttachmentViewerScreen extends StatefulWidget {
  const AttachmentViewerScreen({
    super.key,
    required this.attachments,
    this.initialIndex = 0,
  });

  final List<TransactionAttachment> attachments;
  final int initialIndex;

  @override
  State<AttachmentViewerScreen> createState() => _AttachmentViewerScreenState();
}

class _AttachmentViewerScreenState extends State<AttachmentViewerScreen> {
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.attachments.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.attachments.length - 1);
  }

  TransactionAttachment? get _attachment =>
      widget.attachments.isEmpty ? null : widget.attachments[_index];

  File? get _file {
    final attachment = _attachment;
    return attachment == null ? null : File(attachment.filePath);
  }

  bool get _missing {
    final file = _file;
    return file == null || !file.existsSync();
  }

  void _previous() {
    if (_index > 0) setState(() => _index--);
  }

  void _next() {
    if (_index < widget.attachments.length - 1) setState(() => _index++);
  }

  Future<void> _share() async {
    final attachment = _attachment;
    if (attachment == null || _missing) return;
    try {
      await FileDeliveryService.shareFile(
        path: attachment.filePath,
        subject: attachment.displayName,
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not share this file: $error',
          error: true,
        );
      }
    }
  }

  Future<void> _save() async {
    final attachment = _attachment;
    final file = _file;
    if (attachment == null || file == null || _missing) return;
    try {
      final bytes = await file.readAsBytes();
      final saved = await FileDeliveryService.saveBytes(
        bytes: bytes,
        fileName: attachment.displayName,
        mimeType: AttachmentService.mimeTypeForName(attachment.displayName),
      );
      if (mounted && saved) {
        showAppSnackBar(context, 'Saved ${attachment.displayName}');
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not save this file: $error',
          error: true,
        );
      }
    }
  }

  String get _sizeLabel {
    final file = _file;
    if (file == null || _missing) return 'Unavailable';
    try {
      final bytes = file.lengthSync();
      if (bytes < 1024) return '$bytes B';
      if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } catch (_) {
      return 'Unknown size';
    }
  }

  @override
  Widget build(BuildContext context) {
    final attachment = _attachment;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attachment'),
        actions: [
          IconButton(
            tooltip: 'Save a copy',
            onPressed: (attachment == null || _missing) ? null : _save,
            icon: const Icon(Icons.save_alt_rounded),
          ),
          IconButton(
            tooltip: 'Share',
            onPressed: (attachment == null || _missing) ? null : _share,
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: attachment == null
            ? const EmptyState(
                icon: Icons.attachment_outlined,
                title: 'No attachment',
                message: 'This transaction has no files to show.',
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        Icon(
                          attachment.isImage
                              ? Icons.image_outlined
                              : Icons.description_outlined,
                          size: 18,
                          color: AppColors.muted(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            attachment.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '$_sizeLabel • ${AppDate.displayDate(attachment.createdAt)}'
                        ' • ${attachment.isImage ? 'Image' : 'Document'}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.muted(context)),
                      ),
                    ),
                  ),
                  Expanded(child: _buildContent(context, attachment)),
                  if (widget.attachments.length > 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Previous attachment',
                            onPressed: _index == 0 ? null : _previous,
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                          Expanded(
                            child: Text(
                              '${_index + 1} of ${widget.attachments.length}',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next attachment',
                            onPressed: _index >= widget.attachments.length - 1
                                ? null
                                : _next,
                            icon: const Icon(Icons.chevron_right_rounded),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, TransactionAttachment attachment) {
    if (_missing) {
      return const EmptyState(
        icon: Icons.broken_image_outlined,
        title: 'File not available',
        message:
            'This file is no longer on the device. It may have been removed '
            'or the backup did not include it.',
      );
    }
    final file = _file!;
    if (!attachment.isImage) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.description_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 14),
              Text(
                attachment.displayName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Documents open in your other apps. Use Share or Save a copy '
                'above — NAMU itself stays offline.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
            ],
          ),
        ),
      );
    }
    return InteractiveViewer(
      minScale: 0.8,
      maxScale: 4,
      child: Center(
        child: Image.file(
          file,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => const EmptyState(
            icon: Icons.broken_image_outlined,
            title: 'Could not display this image',
            message: 'The file may be damaged or in an unsupported format.',
          ),
        ),
      ),
    );
  }
}
