import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class WsMessageService extends ChangeNotifier {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  String _url = '';
  bool _enabled = false;
  bool _connected = false;
  final List<WsMessage> _messages = [];
  WsMessage? _latestPageMessage;

  bool get connected => _connected;
  String get url => _url;
  List<WsMessage> get messages => List.unmodifiable(_messages);
  WsMessage? get latestPageMessage => _latestPageMessage;

  void connect(String url) {
    final nextUrl = url.trim();
    if (nextUrl.isEmpty) {
      disconnect();
      return;
    }
    _enabled = true;
    if (_url == nextUrl && _channel != null) return;
    _url = nextUrl;
    _open();
  }

  void disconnect() {
    _enabled = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _connected = false;
    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(_channel?.sink.close());
    _channel = null;
    notifyListeners();
  }

  void clear() {
    _messages.clear();
    _latestPageMessage = null;
    notifyListeners();
  }

  void _open() {
    _reconnectTimer?.cancel();
    _connected = false;
    unawaited(_subscription?.cancel());
    unawaited(_channel?.sink.close());
    _subscription = null;
    _channel = null;
    notifyListeners();

    try {
      final channel = WebSocketChannel.connect(Uri.parse(_url));
      _channel = channel;
      _subscription = channel.stream.listen(
        _handleMessage,
        onDone: _handleClosed,
        onError: (_) => _handleClosed(),
      );
      _connected = true;
      notifyListeners();
    } catch (_) {
      _handleClosed();
    }
  }

  void _handleMessage(dynamic raw) {
    final message = WsMessage.fromRaw('$raw');
    _messages.add(message);
    if (_messages.length > 50) {
      _messages.removeRange(0, _messages.length - 50);
    }
    if (message.shouldShowOnPage) _latestPageMessage = message;
    notifyListeners();
  }

  void _handleClosed() {
    if (!_connected && !_enabled) return;
    _connected = false;
    notifyListeners();
    if (!_enabled || _url.isEmpty) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), _open);
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}

class WsMessage {
  WsMessage({
    required this.sequence,
    required this.category,
    required this.time,
    required this.raw,
    this.key,
    this.title,
    this.message,
    this.type,
    this.percentage,
    this.close,
  });

  final int sequence;
  final String category;
  final DateTime time;
  final String raw;
  final String? key;
  final String? title;
  final String? message;
  final String? type;
  final double? percentage;
  final bool? close;

  bool get shouldShowOnPage => category != 'log' && category != 'console';

  String get displayTitle {
    if (title?.trim().isNotEmpty == true) return title!.trim();
    if (category.trim().isNotEmpty) return category.trim();
    return 'WS';
  }

  String get displayMessage {
    if (message?.trim().isNotEmpty == true) return message!.trim();
    return raw;
  }

  factory WsMessage.fromRaw(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException();
      final data = decoded['data'];
      final map = data is Map ? data : const {};
      return WsMessage(
        sequence: DateTime.now().microsecondsSinceEpoch,
        category: '${decoded['category'] ?? 'message'}',
        time: DateTime.now(),
        raw: raw,
        key: _string(map['key']),
        title: _string(map['title']),
        message: _string(map['msg']),
        type: _string(map['type']),
        percentage: _number(map['percentage']),
        close: map['close'] == true,
      );
    } catch (_) {
      return WsMessage(
        sequence: DateTime.now().microsecondsSinceEpoch,
        category: 'message',
        time: DateTime.now(),
        raw: raw,
        message: raw,
      );
    }
  }

  static String? _string(Object? value) {
    if (value == null) return null;
    final text = '$value';
    return text.isEmpty ? null : text;
  }

  static double? _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value');
  }
}
