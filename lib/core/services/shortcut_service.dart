import 'dart:async';

import 'package:flutter/services.dart';

/// Receives Android app-shortcut / deep-link routes (`namu://add`,
/// `namu://search`, `namu://overdue`, `namu://entities`, `namu://home`).
///
/// The native side stores the cold-start intent until Dart asks for it and
/// pushes later intents over the same channel. Everything is local; no
/// network or account is involved.
class ShortcutService {
  ShortcutService([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(_channelName);

  static final ShortcutService instance = ShortcutService();

  static const String _channelName = 'namu/shortcuts';

  final MethodChannel _channel;
  final StreamController<String> _controller =
      StreamController<String>.broadcast();
  bool _handlerSet = false;

  /// Routes pushed while the app is already running.
  Stream<String> get routes {
    _ensureHandler();
    return _controller.stream;
  }

  Future<String?> initialRoute() async {
    _ensureHandler();
    try {
      final data = await _channel.invokeMethod<String>('getInitialRoute');
      return routeFromData(data);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Parses a `namu://<route>` deep-link value into a route name.
  static String? routeFromData(String? data) {
    if (data == null || data.isEmpty) return null;
    final uri = Uri.tryParse(data);
    if (uri == null) return null;
    final candidate = uri.host.isNotEmpty
        ? uri.host
        : uri.path.replaceAll('/', '');
    return switch (candidate) {
      'add' ||
      'receive' ||
      'search' ||
      'overdue' ||
      'entities' ||
      'home' => candidate,
      _ => null,
    };
  }

  void _ensureHandler() {
    if (_handlerSet) return;
    _handlerSet = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShortcut') {
        final route = routeFromData(call.arguments as String?);
        if (route != null) _controller.add(route);
      }
    });
  }
}
