import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/models.dart';
import '../core/network/bridge_api.dart';
import '../core/network/bridge_ws.dart';
import '../core/storage/host_storage.dart';

final hostStorageProvider = Provider<HostStorage>((ref) => HostStorage());

class HostsState {
  final bool loading;
  final List<HostConfig> hosts;
  final String? activeHostId;

  const HostsState({
    this.loading = true,
    this.hosts = const [],
    this.activeHostId,
  });

  HostConfig? get activeHost {
    if (hosts.isEmpty) return null;
    return hosts.firstWhere(
      (h) => h.hostId == activeHostId,
      orElse: () => hosts.first,
    );
  }
}

class HostsNotifier extends StateNotifier<HostsState> {
  final HostStorage _storage;

  HostsNotifier(this._storage) : super(const HostsState()) {
    _init();
  }

  Future<void> _init() async {
    final hosts = await _storage.loadHosts();
    final activeId = await _storage.loadActiveHostId();
    state = HostsState(loading: false, hosts: hosts, activeHostId: activeId ?? hosts.firstOrNull?.hostId);
  }

  Future<void> addOrUpdateHost(HostConfig host) async {
    final updated = [...state.hosts.where((h) => h.hostId != host.hostId), host];
    await _storage.saveHosts(updated);
    await _storage.saveActiveHostId(host.hostId);
    state = HostsState(loading: false, hosts: updated, activeHostId: host.hostId);
  }

  Future<void> selectHost(String hostId) async {
    await _storage.saveActiveHostId(hostId);
    state = HostsState(loading: false, hosts: state.hosts, activeHostId: hostId);
  }

  Future<void> removeHost(String hostId) async {
    final updated = state.hosts.where((h) => h.hostId != hostId).toList();
    final nextId = updated.isEmpty ? null : (state.activeHostId == hostId ? updated.first.hostId : state.activeHostId);
    await _storage.saveHosts(updated);
    await _storage.saveActiveHostId(nextId);
    state = HostsState(loading: false, hosts: updated, activeHostId: nextId);
  }
}

final hostsProvider = StateNotifierProvider<HostsNotifier, HostsState>(
  (ref) => HostsNotifier(ref.watch(hostStorageProvider)),
);

final activeHostProvider = Provider<HostConfig?>((ref) => ref.watch(hostsProvider).activeHost);

final bridgeApiProvider = Provider<BridgeApi?>((ref) {
  final host = ref.watch(activeHostProvider);
  if (host == null) return null;
  return BridgeApi(baseUrl: host.baseUrl, token: host.token);
});

class WsState {
  final bool connected;
  final Map<String, PendingApproval> pendingApprovals;
  final Map<String, String> streamingBuffers; // sessionId -> latest delta text
  final int resyncCounter;
  final String? error;

  const WsState({
    this.connected = false,
    this.pendingApprovals = const {},
    this.streamingBuffers = const {},
    this.resyncCounter = 0,
    this.error,
  });

  WsState copyWith({
    bool? connected,
    Map<String, PendingApproval>? pendingApprovals,
    Map<String, String>? streamingBuffers,
    int? resyncCounter,
    String? error,
    bool clearError = false,
  }) =>
      WsState(
        connected: connected ?? this.connected,
        pendingApprovals: pendingApprovals ?? this.pendingApprovals,
        streamingBuffers: streamingBuffers ?? this.streamingBuffers,
        resyncCounter: resyncCounter ?? this.resyncCounter,
        error: clearError ? null : (error ?? this.error),
      );
}

class WsController extends StateNotifier<WsState> {
  final Ref _ref;
  BridgeWsClient? _client;

  WsController(this._ref) : super(const WsState()) {
    _ref.listen<HostConfig?>(activeHostProvider, (prev, next) {
      if (prev?.hostId != next?.hostId || prev?.token != next?.token) {
        _reconnectForHost(next);
      }
    }, fireImmediately: true);
  }

  void _reconnectForHost(HostConfig? host) {
    _client?.dispose();
    _client = null;
    state = const WsState();
    if (host == null) return;

    _client = BridgeWsClient(
      host: host,
      onConnectionChanged: (connected) {
        if (mounted) state = state.copyWith(connected: connected);
      },
      onEvent: _handleEvent,
    )..connect();
  }

  void _handleEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['type'] as String? ?? '';
    final sessionId = event['sessionId'] as String?;
    final payload = (event['payload'] as Map<String, dynamic>?) ?? {};

    switch (type) {
      case 'server.error':
        final message = payload['message'] as String? ?? '服务端错误';
        state = state.copyWith(error: message);
        break;
      case 'server.resync_required':
      case 'session.updated':
        state = state.copyWith(resyncCounter: state.resyncCounter + 1);
        _ref.invalidate(sessionsProvider);
        break;
      case 'session.delta':
        if (sessionId == null) return;
        if (payload['channel'] == 'thinking') return;
        final text = payload['text'] as String? ?? '';
        if (text.isEmpty) return;
        final buffers = Map<String, String>.from(state.streamingBuffers);
        buffers[sessionId] = (buffers[sessionId] ?? '') + text;
        state = state.copyWith(streamingBuffers: buffers);
        break;
      case 'session.input_required':
        if (sessionId == null) return;
        final approvals = Map<String, PendingApproval>.from(state.pendingApprovals);
        approvals[sessionId] = PendingApproval(
          sessionId: sessionId,
          requestId: payload['requestId'] as String? ?? '',
          kind: payload['kind'] as String? ?? 'approval',
          title: payload['title'] as String? ?? '需要确认',
          detail: payload['detail'] as String? ?? '',
          options: ((payload['options'] as List<dynamic>?) ?? []).map((e) => e.toString()).toList(),
          multi: payload['multi'] == true,
          placeholder: payload['placeholder'] as String? ?? '',
        );
        state = state.copyWith(pendingApprovals: approvals);
        _ref.invalidate(sessionsProvider);
        break;
      case 'session.turn_completed':
        if (sessionId != null) {
          final buffers = Map<String, String>.from(state.streamingBuffers)..remove(sessionId);
          state = state.copyWith(streamingBuffers: buffers, resyncCounter: state.resyncCounter + 1);
        }
        final error = payload['error'];
        if (error is String && error.isNotEmpty) {
          state = state.copyWith(error: error);
        }
        _ref.invalidate(sessionsProvider);
        break;
    }
  }

  void clearError() => state = state.copyWith(clearError: true);

  void ensureConnected() => _client?.ensureConnected();

  void subscribeSession(String sessionId) {
    _client?.send('session.subscribe', sessionId: sessionId);
  }

  void unsubscribeSession(String sessionId) {
    _client?.send('session.unsubscribe', sessionId: sessionId);
  }

  void sendPrompt(String sessionId, String text) {
    _client?.send('session.prompt', sessionId: sessionId, payload: {
      'text': text,
    });
  }

  Future<String?> setModelRole(String sessionId, String role) async {
    final client = _client;
    if (client == null) return 'WebSocket 未连接';
    try {
      final response = await client.request(
        'session.set_model_role',
        sessionId: sessionId,
        payload: {'role': role},
      );
      final payload = (response['payload'] as Map<String, dynamic>?) ?? {};
      if (response['type'] == 'server.ack' && payload['ok'] != false) {
        _ref.invalidate(sessionsProvider);
        return null;
      }
      return payload['message']?.toString() ?? '切换模型角色失败';
    } catch (e) {
      return '$e';
    }
  }

  void abortSession(String sessionId) {
    _client?.send('session.abort', sessionId: sessionId);
  }

  void createSession({required String cwd, String modelRole = 'default', String? initialPrompt}) {
    _client?.send('session.create', payload: {
      'cwd': cwd,
      'modelRole': modelRole,
      if (initialPrompt != null && initialPrompt.isNotEmpty) 'initialPrompt': initialPrompt,
    });
  }

  void resumeSession(String sessionId, {required String cwd}) {
    _client?.send('session.resume', sessionId: sessionId, payload: {'cwd': cwd});
  }

  void respondApproval(
    PendingApproval approval, {
    String? decision,
    List<String>? selectedOptions,
    String? text,
  }) {
    _client?.send('session.respond', sessionId: approval.sessionId, payload: {
      'requestId': approval.requestId,
      if (decision != null) 'decision': decision,
      if (selectedOptions != null) 'selectedOptions': selectedOptions,
      if (text != null) 'text': text,
    });
    final approvals = Map<String, PendingApproval>.from(state.pendingApprovals)..remove(approval.sessionId);
    state = state.copyWith(pendingApprovals: approvals);
  }

  @override
  void dispose() {
    _client?.dispose();
    super.dispose();
  }
}

final wsControllerProvider = StateNotifierProvider<WsController, WsState>((ref) => WsController(ref));

final sessionsProvider = FutureProvider<List<SessionSummary>>((ref) async {
  final api = ref.watch(bridgeApiProvider);
  if (api == null) return [];
  return api.listSessions(limit: 80);
});

final modelRolesProvider = FutureProvider<Map<String, String>>((ref) async {
  final api = ref.watch(bridgeApiProvider);
  if (api == null) return const {'default': ''};
  try {
    final roles = await api.getModelRoles();
    return roles.isEmpty ? const {'default': ''} : roles;
  } catch (_) {
    return const {'default': ''};
  }
});

final statsProvider = FutureProvider.family<StatsSummary?, String>((ref, range) async {
  final api = ref.watch(bridgeApiProvider);
  if (api == null) return null;
  return api.getStatsSummary(range: range);
});
