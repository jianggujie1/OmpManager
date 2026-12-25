enum SessionStatus { idle, running, waitingInput, error, archived }

SessionStatus parseSessionStatus(String? raw) {
  switch (raw) {
    case 'running':
      return SessionStatus.running;
    case 'waiting_input':
      return SessionStatus.waitingInput;
    case 'error':
      return SessionStatus.error;
    case 'archived':
      return SessionStatus.archived;
    case 'idle':
    default:
      return SessionStatus.idle;
  }
}

class HostConfig {
  final String hostId;
  final String hostname;
  final String baseUrl;
  final String token;
  final String deviceId;
  final String os; // 'win32' | 'darwin' | 'linux'
  final String arch;
  final String pathSep;
  final String ompVersion;

  const HostConfig({
    required this.hostId,
    required this.hostname,
    required this.baseUrl,
    required this.token,
    required this.deviceId,
    required this.os,
    required this.arch,
    required this.pathSep,
    required this.ompVersion,
  });

  String get osLabel {
    switch (os) {
      case 'win32':
        return 'Windows';
      case 'darwin':
        return 'macOS';
      case 'linux':
        return 'Linux';
      default:
        return os;
    }
  }

  Map<String, dynamic> toJson() => {
        'hostId': hostId,
        'hostname': hostname,
        'baseUrl': baseUrl,
        'token': token,
        'deviceId': deviceId,
        'os': os,
        'arch': arch,
        'pathSep': pathSep,
        'ompVersion': ompVersion,
      };

  factory HostConfig.fromJson(Map<String, dynamic> json) => HostConfig(
        hostId: json['hostId'] as String,
        hostname: json['hostname'] as String? ?? 'unknown-host',
        baseUrl: (json['baseUrl'] as String).replaceAll(RegExp(r'/+$'), ''),
        token: json['token'] as String,
        deviceId: json['deviceId'] as String? ?? '',
        os: json['os'] as String? ?? 'unknown',
        arch: json['arch'] as String? ?? '',
        pathSep: json['pathSep'] as String? ?? '/',
        ompVersion: json['ompVersion'] as String? ?? 'unknown',
      );
}

class SessionSummary {
  final String sessionId;
  final String title;
  final String cwd;
  final SessionStatus status;
  final int pendingApprovalCount;
  final String modelRole;
  final String? leafId;
  final int entryCount;
  final DateTime updatedAt;

  const SessionSummary({
    required this.sessionId,
    required this.title,
    required this.cwd,
    required this.status,
    required this.pendingApprovalCount,
    required this.modelRole,
    required this.leafId,
    required this.entryCount,
    required this.updatedAt,
  });

  bool get needsYou => status == SessionStatus.waitingInput || pendingApprovalCount > 0;

  factory SessionSummary.fromJson(Map<String, dynamic> json) => SessionSummary(
        sessionId: json['sessionId'] as String,
        title: json['title'] as String? ?? 'Untitled Session',
        cwd: json['cwd'] as String? ?? '',
        status: parseSessionStatus(json['status'] as String?),
        pendingApprovalCount: (json['pendingApprovalCount'] as num?)?.toInt() ?? 0,
        modelRole: json['modelRole'] as String? ?? 'default',
        leafId: json['leafId'] as String?,
        entryCount: (json['entryCount'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
      );
}

class SessionEntryImage {
  final String blobId;
  final String mimeType;

  const SessionEntryImage({required this.blobId, required this.mimeType});

  factory SessionEntryImage.fromJson(Map<String, dynamic> json) => SessionEntryImage(
        blobId: json['blobId'] as String? ?? '',
        mimeType: json['mimeType'] as String? ?? 'image/png',
      );
}

class SessionEntry {
  final String id;
  final int index;
  final String kind;
  final String? role;
  final String content;
  final List<SessionEntryImage> images;
  final DateTime timestamp;
  final bool isStreaming;

  const SessionEntry({
    required this.id,
    required this.index,
    required this.kind,
    this.role,
    required this.content,
    this.images = const [],
    required this.timestamp,
    this.isStreaming = false,
  });

  factory SessionEntry.fromJson(Map<String, dynamic> json) => SessionEntry(
        id: json['id'] as String? ?? 'entry',
        index: (json['index'] as num?)?.toInt() ?? 0,
        kind: json['kind'] as String? ?? 'unknown',
        role: json['role'] as String?,
        content: json['content'] as String? ?? '',
        images: ((json['images'] as List<dynamic>?) ?? [])
            .whereType<Map<String, dynamic>>()
            .map(SessionEntryImage.fromJson)
            .toList(),
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ?? DateTime.now(),
      );

  SessionEntry copyWith({String? content, bool? isStreaming}) => SessionEntry(
        id: id,
        index: index,
        kind: kind,
        role: role,
        content: content ?? this.content,
        images: images,
        timestamp: timestamp,
        isStreaming: isStreaming ?? this.isStreaming,
      );
}

class PendingApproval {
  final String sessionId;
  final String requestId;
  final String kind; // 'approval' | 'choice' | 'confirm' | 'text'
  final String title;
  final String detail;
  final List<String> options;
  final bool multi;
  final String placeholder;

  const PendingApproval({
    required this.sessionId,
    required this.requestId,
    required this.kind,
    required this.title,
    required this.detail,
    required this.options,
    this.multi = false,
    this.placeholder = '',
  });
}

class ModelStats {
  final String model;
  final int inputTokens;
  final int outputTokens;
  final double estimatedCostUsd;

  const ModelStats({
    required this.model,
    required this.inputTokens,
    required this.outputTokens,
    required this.estimatedCostUsd,
  });

  factory ModelStats.fromJson(Map<String, dynamic> json) => ModelStats(
        model: json['model'] as String? ?? 'unknown',
        inputTokens: (json['inputTokens'] as num?)?.toInt() ?? 0,
        outputTokens: (json['outputTokens'] as num?)?.toInt() ?? 0,
        estimatedCostUsd: (json['estimatedCostUsd'] as num?)?.toDouble() ?? 0,
      );
}

class StatsSummary {
  final String range;
  final bool available;
  final int totalSessions;
  final int totalInputTokens;
  final int totalOutputTokens;
  final double estimatedCostUsd;
  final List<ModelStats> byModel;

  const StatsSummary({
    required this.range,
    required this.available,
    required this.totalSessions,
    required this.totalInputTokens,
    required this.totalOutputTokens,
    required this.estimatedCostUsd,
    required this.byModel,
  });

  factory StatsSummary.fromJson(Map<String, dynamic> json) => StatsSummary(
        range: json['range'] as String? ?? '7d',
        available: json['available'] as bool? ?? false,
        totalSessions: (json['totalSessions'] as num?)?.toInt() ?? 0,
        totalInputTokens: (json['totalInputTokens'] as num?)?.toInt() ?? 0,
        totalOutputTokens: (json['totalOutputTokens'] as num?)?.toInt() ?? 0,
        estimatedCostUsd: (json['estimatedCostUsd'] as num?)?.toDouble() ?? 0,
        byModel: ((json['byModel'] as List<dynamic>?) ?? [])
            .map((e) => ModelStats.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
