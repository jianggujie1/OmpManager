import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/bridge_api.dart';
import '../../core/platform_info.dart';
import '../../core/theme.dart';
import '../../providers/bridge_providers.dart';

class PairHostScreen extends ConsumerStatefulWidget {
  const PairHostScreen({super.key});

  @override
  ConsumerState<PairHostScreen> createState() => _PairHostScreenState();
}

class _PairHostScreenState extends ConsumerState<PairHostScreen> {
  final _urlController = TextEditingController();
  final _codeController = TextEditingController();
  final _jsonController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _codeController.dispose();
    _jsonController.dispose();
    super.dispose();
  }

  void _applyJsonPayload() {
    try {
      final map =
          jsonDecode(_jsonController.text.trim()) as Map<String, dynamic>;
      _urlController.text = (map['baseUrl'] as String? ?? '').trim();
      _codeController.text = (map['pairCode'] as String? ?? '').trim();
      setState(() => _error = null);
    } catch (_) {
      setState(() => _error = 'JSON 格式不正确，请直接粘贴 omp-bridge pair 的输出。');
    }
  }

  Future<void> _submit() async {
    final url = _urlController.text.trim();
    final code = _codeController.text.trim();
    if (url.isEmpty || code.isEmpty) {
      setState(() => _error = '请填写 Tailscale URL 和配对码。');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final host = await BridgeApi.pair(
        baseUrl: url,
        pairCode: code,
        deviceName: localDeviceName,
        platform: localPlatformName,
      );
      await ref.read(hostsProvider.notifier).addOrUpdateHost(host);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() {
        _error = '配对失败：$e';
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('配对宿主机')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            '在宿主机运行 omp-bridge pair，将生成的 JSON 粘贴到这里（后续可接入扫码）。',
            style: TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _jsonController,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: '快速粘贴配对 JSON（可选）',
              hintText:
                  '{"baseUrl":"https://host.ts.net","pairCode":"XXXX-XXXX"}',
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
              label: const Text('解析填充'),
              onPressed: _applyJsonPayload,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _urlController,
            decoration: const InputDecoration(
              labelText: 'Tailscale HTTPS 地址',
              hintText: 'https://dev-win11.example.ts.net',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codeController,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: '一次性配对码',
              hintText: '8F3K-29QX',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppTheme.danger)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('连接并保存'),
          ),
        ],
      ),
    );
  }
}
