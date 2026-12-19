import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/services/attachment_service.dart';
import 'package:namu/features/transactions/presentation/attachment_viewer_screen.dart';
import 'package:namu/shared/models/ledger_transaction.dart';

void main() {
  group('AttachmentService file typing', () {
    test('mime types cover images and documents', () {
      expect(AttachmentService.mimeTypeForName('a.jpg'), 'image/jpeg');
      expect(AttachmentService.mimeTypeForName('a.PNG'), 'image/png');
      expect(AttachmentService.mimeTypeForName('a.heic'), 'image/heic');
      expect(AttachmentService.mimeTypeForName('a.pdf'), 'application/pdf');
      expect(
        AttachmentService.mimeTypeForName('a.docx'),
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      expect(
        AttachmentService.mimeTypeForName('a.bin'),
        'application/octet-stream',
      );
      expect(AttachmentService.fileTypeForName('a.webp'), 'image');
      expect(AttachmentService.fileTypeForName('a.pdf'), 'document');
    });
  });

  group('AttachmentViewerScreen', () {
    testWidgets('missing files show a clear unavailable state', (tester) async {
      final attachment = TransactionAttachment(
        transactionId: 1,
        filePath: '/definitely/not/here/receipt.jpg',
        fileType: 'image',
        fileName: 'receipt.jpg',
        createdAt: DateTime(2025, 3, 1),
      );
      await tester.pumpWidget(
        MaterialApp(home: AttachmentViewerScreen(attachments: [attachment])),
      );
      await tester.pump();

      expect(find.text('File not available'), findsOneWidget);
      final share = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.ios_share_rounded),
      );
      expect(share.onPressed, isNull);
    });

    testWidgets('documents explain share/save instead of fake preview', (
      tester,
    ) async {
      // Synchronous IO: async file work never completes inside testWidgets'
      // fake-async zone.
      final dir = Directory.systemTemp.createTempSync('namu_attach_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/invoice.pdf');
      file.writeAsBytesSync([37, 80, 68, 70]);
      final attachment = TransactionAttachment(
        transactionId: 1,
        filePath: file.path,
        fileType: 'document',
        fileName: 'invoice.pdf',
        createdAt: DateTime(2025, 3, 1),
      );

      await tester.pumpWidget(
        MaterialApp(home: AttachmentViewerScreen(attachments: [attachment])),
      );
      await tester.pump();

      expect(
        find.textContaining('Documents open in your other apps'),
        findsOneWidget,
      );
      expect(find.text('invoice.pdf'), findsWidgets);
      final share = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.ios_share_rounded),
      );
      expect(share.onPressed, isNotNull);
    });

    testWidgets('multiple attachments show paging controls', (tester) async {
      TransactionAttachment missing(String name) => TransactionAttachment(
        transactionId: 1,
        filePath: '/definitely/not/here/$name',
        fileType: 'image',
        fileName: name,
        createdAt: DateTime(2025, 3, 1),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AttachmentViewerScreen(
            attachments: [missing('a.jpg'), missing('b.jpg')],
          ),
        ),
      );
      await tester.pump();

      expect(find.text('1 of 2'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pump();
      expect(find.text('2 of 2'), findsOneWidget);
    });
  });
}
