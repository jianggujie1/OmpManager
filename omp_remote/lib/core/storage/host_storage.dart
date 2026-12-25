import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models.dart';

class HostStorage {
  static const _keyHosts = 'omp_remote_hosts_v1';
  static const _keyActiveHostId = 'omp_remote_active_host_id_v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<List<HostConfig>> loadHosts() async {
    final raw = await _storage.read(key: _keyHosts);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => HostConfig.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveHosts(List<HostConfig> hosts) async {
    await _storage.write(
      key: _keyHosts,
      value: jsonEncode(hosts.map((h) => h.toJson()).toList()),
    );
  }

  Future<String?> loadActiveHostId() => _storage.read(key: _keyActiveHostId);

  Future<void> saveActiveHostId(String? hostId) async {
    if (hostId == null) {
      await _storage.delete(key: _keyActiveHostId);
    } else {
      await _storage.write(key: _keyActiveHostId, value: hostId);
    }
  }
}
