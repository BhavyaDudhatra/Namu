import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/services/shortcut_service.dart';
import 'package:namu/core/services/widget_service.dart';

void main() {
  group('Shortcut deep links', () {
    test('parses namu routes and rejects unknown ones', () {
      expect(ShortcutService.routeFromData('namu://add'), 'add');
      expect(ShortcutService.routeFromData('namu://search'), 'search');
      expect(ShortcutService.routeFromData('namu://overdue'), 'overdue');
      expect(ShortcutService.routeFromData('namu://entities'), 'entities');
      expect(ShortcutService.routeFromData('namu://home'), 'home');
      expect(ShortcutService.routeFromData('namu://unknown'), isNull);
      expect(ShortcutService.routeFromData('https://example.com'), isNull);
      expect(ShortcutService.routeFromData(null), isNull);
      expect(ShortcutService.routeFromData(''), isNull);
    });
  });

  group('Widget state', () {
    test('encodes headline figures as JSON for the native widget', () {
      final encoded = WidgetService.encodeWidgetState(
        netPaise: 125000,
        receivablePaise: 200000,
        payablePaise: 75000,
        overduePaise: 50000,
        updatedAt: DateTime.utc(2025, 3, 10, 12),
      );
      final decoded = jsonDecode(encoded) as Map<String, Object?>;
      expect(decoded['netPaise'], 125000);
      expect(decoded['receivablePaise'], 200000);
      expect(decoded['payablePaise'], 75000);
      expect(decoded['overduePaise'], 50000);
      expect(decoded['updatedAt'], contains('2025-03-10'));
    });
  });
}
