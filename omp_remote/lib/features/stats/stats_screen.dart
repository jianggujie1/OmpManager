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
    final c = context.appColors;

    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text('用量统计${host != null ? ' · ${host.hostname}' : ''}')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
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
                loading: () => Center(child: CircularProgressIndicator(color: c.accent)),
                error: (err, _) => Center(
                  child: Text('加载失败：$err', style: TextStyle(color: c.textSecondary)),
                ),
                data: (stats) {
                  if (stats == null || !stats.available) {
                    return Center(
                      child: GlassPanel(
                        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
                        child: Text(
                          '宿主机尚未生成 stats.db 统计数据',
                          style: TextStyle(color: c.textSecondary, fontSize: 13.5),
                        ),
                      ),
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _MetricCard(
                              icon: Icons.payments_outlined,
                              tint: c.accent,
                              label: '估算花费',
                              value: '\$${stats.estimatedCostUsd.toStringAsFixed(2)}',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _MetricCard(
                              icon: Icons.south_west_rounded,
                              tint: c.running,
                              label: '输入 Tokens',
                              value: '${stats.totalInputTokens}',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _MetricCard(
                              icon: Icons.north_east_rounded,
                              tint: c.needsYou,
                              label: '输出 Tokens',
                              value: '${stats.totalOutputTokens}',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _MetricCard(
                              icon: Icons.data_usage_rounded,
                              tint: c.accent,
                              label: '记录条数',
                              value: '${stats.totalSessions}',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 10),
                        child: Text('按模型分布', style: Theme.of(context).textTheme.titleMedium),
                      ),
                      if (stats.byModel.isEmpty)
                        GlassPanel(
                          padding: const EdgeInsets.all(20),
                          child: Center(
                            child: Text('该时间范围内没有模型用量',
                                style: TextStyle(color: c.textTertiary, fontSize: 13)),
                          ),
                        )
                      else
                        GlassPanel(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          child: Column(
                            children: [
                              for (var i = 0; i < stats.byModel.length; i++) ...[
                                if (i > 0)
                                  Divider(height: 1, color: c.border, indent: 14, endIndent: 14),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: c.accentSoft,
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Icon(Icons.memory_rounded, color: c.accent, size: 19),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              stats.byModel[i].model,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: c.textPrimary,
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              'in ${stats.byModel[i].inputTokens} / out ${stats.byModel[i].outputTokens}',
                                              style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        '\$${stats.byModel[i].estimatedCostUsd.toStringAsFixed(2)}',
                                        style: TextStyle(
                                          color: c.accent,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color tint;

  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    return GlassPanel(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 16, color: tint),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
