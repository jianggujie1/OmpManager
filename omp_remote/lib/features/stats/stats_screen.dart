import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../providers/bridge_providers.dart';

class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  String _range = '7d';

  @override
  Widget build(BuildContext context) {
    final statsAsync = ref.watch(statsProvider(_range));
    final host = ref.watch(activeHostProvider);

    return Scaffold(
      appBar: AppBar(title: Text('用量统计${host != null ? ' · ${host.hostname}' : ''}')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: '24h', label: Text('24h')),
                ButtonSegment(value: '7d', label: Text('7d')),
                ButtonSegment(value: '30d', label: Text('30d')),
                ButtonSegment(value: 'all', label: Text('All')),
              ],
              selected: {_range},
              onSelectionChanged: (set) => setState(() => _range = set.first),
            ),
          ),
          Expanded(
            child: statsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('加载失败：$err')),
              data: (stats) {
                if (stats == null || !stats.available) {
                  return const Center(
                    child: Text('宿主机尚未生成 stats.db 统计数据', style: TextStyle(color: Colors.white60)),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _MetricCard(label: '估算花费', value: '\$${stats.estimatedCostUsd.toStringAsFixed(2)}'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MetricCard(label: '输入 Tokens', value: '${stats.totalInputTokens}'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _MetricCard(label: '输出 Tokens', value: '${stats.totalOutputTokens}'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MetricCard(label: '记录条数', value: '${stats.totalSessions}'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text('按模型分布', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    for (final m in stats.byModel)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(m.model, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('in ${m.inputTokens} / out ${m.outputTokens}'),
                          trailing: Text(
                            '\$${m.estimatedCostUsd.toStringAsFixed(2)}',
                            style: const TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;

  const _MetricCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: Colors.white60)),
            const SizedBox(height: 6),
            Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
