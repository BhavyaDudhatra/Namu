import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/services/file_delivery_service.dart';
import '../../core/theme/app_colors.dart';
import 'common.dart';

enum _ExportChoice { save, share }

/// Shows the platform save sheet or the share sheet for a generated file.
Future<void> showExportOptions(
  BuildContext context, {
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  required String title,
  String? subtitle,
}) async {
  final choice = await showModalBottomSheet<_ExportChoice>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
            ],
            const SizedBox(height: 18),
            _ExportAction(
              icon: Icons.download_rounded,
              title: 'Save to device',
              subtitle: 'Choose a folder with the system file picker.',
              onTap: () => Navigator.pop(context, _ExportChoice.save),
            ),
            const SizedBox(height: 10),
            _ExportAction(
              icon: Icons.ios_share_rounded,
              title: 'Share file',
              subtitle: 'Send using any app installed on your phone.',
              onTap: () => Navigator.pop(context, _ExportChoice.share),
            ),
          ],
        ),
      ),
    ),
  );

  if (choice == null || !context.mounted) return;

  try {
    if (choice == _ExportChoice.save) {
      final saved = await FileDeliveryService.saveBytes(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
      );
      if (!context.mounted) return;
      if (saved) {
        showAppSnackBar(context, 'Saved $fileName');
      } else {
        showAppSnackBar(
          context,
          'No file was saved. You can try Share file instead.',
          error: true,
        );
      }
    } else {
      final path = await FileDeliveryService.writeToExports(bytes, fileName);
      await FileDeliveryService.shareFile(path: path, subject: 'NAMU · $title');
    }
  } catch (error) {
    if (context.mounted) {
      showAppSnackBar(
        context,
        'Could not save or share the file: $error',
        error: true,
      );
    }
  }
}

class _ExportAction extends StatelessWidget {
  const _ExportAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.lineColor(context)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary
                      .withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: Theme.of(context).colorScheme.primary,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: AppColors.muted(context)),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.muted(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
