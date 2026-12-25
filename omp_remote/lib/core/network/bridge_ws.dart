import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models.dart';

typedef WsEventCallback = void Function(Map<String, dynamic> event);

class BridgeWsClient {
  final HostConfig host;
  final WsEventCallback onEvent;
  final void Function(bool connected) onConnectionChanged;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;
  int _retryCount = 0;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};

  String? epoch;
  int lastSeq = 0;

  BridgeWsClient({
    required this.host,
    required this.onEvent,
    required this.onConnectionChanged,
  });

  Uri _buildWsUri() {
    final httpUri = Uri.parse(host.baseUrl);
    final scheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    return httpUri.replace(
      scheme: scheme,
      path: '/ws',
      queryParameters: {
        'token': host.token,
        'last_seq': '$lastSeq',
      },
    );
  }

  void connect() {
    if (_disposed || _channel != null) return;
    try {
      final channel = WebSocketChannel.connect(_buildWsUri());
      _channel = channel;
      _sub = channel.stream.listen(
        (raw) {
          if (_retryCount != 0) _retryCount = 0;
          onConnectionChanged(true);
          try {
            final msg = jsonDecode(raw as String) as Map<String, dynamic>;
            final msgEpoch = msg['epoch'] as String?;
            if (msgEpoch != null) epoch = msgEpoch;
            final seq = (msg['seq'] as num?)?.toInt();
            if (seq != null && seq > lastSeq) lastSeq = seq;
            final replyTo = msg['replyTo'] as String?;
            if (replyTo != null && _pending.containsKey(replyTo)) {
              final completer = _pending.remove(replyTo)!;
              completer.complete(msg);
              return;
            }
            onEvent(msg);
          } catch (_) {
            // Ignore malformed event frames.
          }
        },
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: true,
      );
      _startPing();
    } catch (_) {
      _handleDisconnect();
    }
  }

  void ensureConnected() {
    if (_disposed) return;
    if (_channel == null) {
      connect();
    } else {
      send('client.ping', payload: {'lastSeq': lastSeq, if (epoch != null) 'epoch': epoch});
    }
  }

  String? send(String type, {String? sessionId, Map<String, dynamic>? payload}) {
    final ch = _channel;
    if (ch == null) return null;
    final reqId = 'req_${DateTime.now().microsecondsSinceEpoch}_${_pending.length}';
    ch.sink.add(jsonEncode({
      'id': reqId,
      'type': type,
      if (sessionId != null) 'sessionId': sessionId,
      'payload': payload ?? {},
    }));
    return reqId;
  }

  Future<Map<String, dynamic>> request(
    String type, {
    String? sessionId,
    Map<String, dynamic>? payload,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final ch = _channel;
    if (ch == null || _disposed) {
      throw StateError('WebSocket 未连接');
    }
    final reqId = 'req_${DateTime.now().microsecondsSinceEpoch}_${_pending.length}';
    final completer = Completer<Map<String, dynamic>>();
    _pending[reqId] = completer;
    try {
      ch.sink.add(jsonEncode({
        'id': reqId,
        'type': type,
        if (sessionId != null) 'sessionId': sessionId,
        'payload': payload ?? {},
      }));
    } catch (e) {
      _pending.remove(reqId);
      rethrow;
    }
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(reqId);
        throw TimeoutException('请求超时：$type');
      },
    );
  }

  void _startPing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      send('client.ping', payload: {'lastSeq': lastSeq, if (epoch != null) 'epoch': epoch});
    });
  }

  void _failPending() {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('WebSocket 已断开'));
      }
    }
    _pending.clear();
  }

  void _handleDisconnect() {
    _pingTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    _channel = null;
    _failPending();
    onConnectionChanged(false);
    if (_disposed) return;

    final backoffSec = min(pow(2, _retryCount).toInt(), 15);
    _retryCount += 1;
    final jitterMs = Random().nextInt(400);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: backoffSec, milliseconds: jitterMs), connect);
  }

  void dispose() {
    _disposed = true;
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _channel = null;
    _failPending();
  }
}
