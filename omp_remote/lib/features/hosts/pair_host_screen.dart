import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/bridge_api.dart';
import '../../core/platform_info.dart';
import '../../core/theme.dart';
import '../../providers/bridge_providers.dart';
import 'qr_scan_screen.dart';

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

  ({String baseUrl, String pairCode}) _decodePayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('二维码内容为空。');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const FormatException('二维码不是 omp-bridge pair 生成的配对内容。');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('配对内容格式不正确。');
    }
    final baseUrl = (decoded['baseUrl'] as String? ?? '').trim();
    final pairCode = (decoded['pairCode'] as String? ?? '').trim();
    if (baseUrl.isEmpty || pairCode.isEmpty) {
      throw const FormatException('配对内容缺少 baseUrl 或 pairCode。');
    }
    final expiresAt = decoded['expiresAt'];
    if (expiresAt is String && expiresAt.isNotEmpty) {
      final expiry = DateTime.tryParse(expiresAt);
      if (expiry != null && expiry.isBefore(DateTime.now().toUtc())) {
        throw const FormatException('二维码已过期，请在宿主机重新运行 omp-bridge pair。');
      }
    }
    return (baseUrl: baseUrl, pairCode: pairCode);
  }

  void _applyPayload(String raw) {
    final payload = _decodePayload(raw);
    _urlController.text = payload.baseUrl;
    _codeController.text = payload.pairCode;
  }

  void _applyJsonPayload() {
    try {
      setState(() {
        _applyPayload(_jsonController.text);
        _error = null;
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'JSON 格式不正确，请直接粘贴 omp-bridge pair 的输出。');
    }
  }

  Future<void> _scanQr() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (!mounted || raw == null) return;
    try {
      setState(() {
        _applyPayload(raw);
        _error = null;
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    await _submit();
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
      if (!mounted) return;
      setState(() {
        _error = '配对失败：$e';
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('配对宿主机')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            GlassPanel(
              padding: const EdgeInsets.all(20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(Icons.link_rounded, color: c.accent, size: 23),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('连接你的宿主机', style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          '在宿主机运行 omp-bridge pair，用手机扫描终端里的二维码即可配对；也可以粘贴 JSON 或手动填写。',
                          style: TextStyle(color: c.textSecondary, fontSize: 13.5, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            GlassPanel(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      label: const Text('扫描二维码'),
                      onPressed: _submitting ? null : _scanQr,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '扫描后会自动解析地址与配对码并完成连接',
                    style: TextStyle(fontSize: 12, color: c.textTertiary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: Divider(color: c.border)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('或手动输入', style: TextStyle(color: c.textTertiary, fontSize: 12)),
                ),
                Expanded(child: Divider(color: c.border)),
              ],
            ),
            const SizedBox(height: 16),
            GlassPanel(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _jsonController,
                    maxLines: 4,
                    style: TextStyle(fontSize: 13, color: c.textPrimary),
                    decoration: const InputDecoration(
                      labelText: '快速粘贴配对 JSON（可选）',
                      hintText: '{"baseUrl":"https://host.ts.net","pairCode":"XXXX-XXXX"}',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                      label: const Text('解析填充'),
                      onPressed: _submitting ? null : _applyJsonPayload,
                    ),
                  ),
                  const SizedBox(height: 6),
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
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: c.danger.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.danger.withValues(alpha: 0.35)),
                      ),
                      child: Text(_error!, style: TextStyle(color: c.danger, fontSize: 12.5)),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('连接并保存'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
