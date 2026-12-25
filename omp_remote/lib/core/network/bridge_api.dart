import 'package:dio/dio.dart';
import '../models.dart';

class BridgeApi {
  final Dio _dio;

  BridgeApi({required String baseUrl, String? token})
      : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl.replaceAll(RegExp(r'/+$'), ''),
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 15),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
          ),
        );

  static Future<HostConfig> pair({
    required String baseUrl,
    required String pairCode,
    required String deviceName,
    required String platform,
  }) async {
    final cleanUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final dio = Dio(BaseOptions(baseUrl: cleanUrl, connectTimeout: const Duration(seconds: 10)));
    final res = await dio.post<Map<String, dynamic>>('/api/pair', data: {
      'pairCode': pairCode.trim(),
      'deviceName': deviceName,
      'platform': platform,
    });
    final data = res.data!;
    final host = data['host'] as Map<String, dynamic>;
    return HostConfig(
      hostId: host['hostId'] as String,
      hostname: host['hostname'] as String? ?? cleanUrl,
      baseUrl: cleanUrl,
      token: data['token'] as String,
      deviceId: data['deviceId'] as String? ?? '',
      os: host['os'] as String? ?? 'unknown',
      arch: host['arch'] as String? ?? '',
      pathSep: host['pathSep'] as String? ?? '/',
      ompVersion: host['ompVersion'] as String? ?? 'unknown',
    );
  }

  Future<Map<String, dynamic>> getHealth() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/health');
    return res.data ?? {};
  }

  Future<List<SessionSummary>> listSessions({bool runningOnly = false, int limit = 50}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/sessions',
      queryParameters: {
        if (runningOnly) 'running': 'true',
        'limit': limit,
      },
    );
    final items = (res.data?['items'] as List<dynamic>?) ?? [];
    return items.map((e) => SessionSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<SessionEntry>> getEntries(String sessionId, {int? afterIndex, int limit = 200}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/sessions/${Uri.encodeComponent(sessionId)}/entries',
      queryParameters: {
        if (afterIndex != null) 'afterIndex': afterIndex,
        'limit': limit,
      },
    );
    final entries = (res.data?['entries'] as List<dynamic>?) ?? [];
    return entries.map((e) => SessionEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Map<String, String>> getModelRoles() async {
    final res = await _dio.get<Map<String, dynamic>>('/api/config/models');
    final roles = (res.data?['roles'] as Map<String, dynamic>?) ?? {};
    return roles.map((key, value) => MapEntry(key, value?.toString() ?? ''));
  }

  Future<StatsSummary> getStatsSummary({String range = '7d'}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/stats/summary',
      queryParameters: {'range': range},
    );
    return StatsSummary.fromJson(res.data ?? {});
  }
}
