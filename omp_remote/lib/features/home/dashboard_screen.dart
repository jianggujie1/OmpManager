import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../providers/bridge_providers.dart';
import '../hosts/pair_host_screen.dart';
import '../stats/stats_screen.dart';
import '../thread/thread_screen.dart';

enum _DashboardFilter { needsYou, running, idle, all }

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  _DashboardFilter _filter = _DashboardFilter.all;

  @override
  void initState() {
    super.initState();
    ref.listenManual<String?>(
      wsControllerProvider.select((s) => s.error),
      (previous, next) {
        if (next == null || next.isEmpty) return;
        ref.read(wsControllerProvider.notifier).clearError();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(next)));
      },
    );
  }

  IconData _osIcon(String os) {
    switch (os) {
      case 'win32':
        return Icons.desktop_windows_rounded;
      case 'darwin':
        return Icons.laptop_mac_rounded;
      case 'linux':
        return Icons.dns_rounded;
      default:
        return Icons.computer_rounded;
    }
  }

  void _openHostSwitcher(BuildContext context, HostsState hostsState) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('切换宿主机', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final host in hostsState.hosts)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: Icon(_osIcon(host.os), color: AppTheme.accent),
                  title: Text(host.hostname),
                  subtitle: Text('${host.osLabel} · ${host.baseUrl}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: host.hostId == hostsState.activeHost?.hostId
                      ? const Icon(Icons.check_circle, color: AppTheme.running)
                      : IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () {
                            ref.read(hostsProvider.notifier).removeHost(host.hostId);
                            Navigator.pop(ctx);
                          },
                        ),
                  onTap: () {
                    ref.read(hostsProvider.notifier).selectHost(host.hostId);
                    Navigator.pop(ctx);
                  },
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('配对新宿主机'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const PairHostScreen()));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openNewSessionDialog(BuildContext context, HostConfig host, List<String> roles) {
    final cwdController = TextEditingController();
    final promptController = TextEditingController();
    final availableRoles = roles.isEmpty ? const ['default'] : roles;
    String modelRole = availableRoles.contains('default') ? 'default' : availableRoles.first;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('在 ${host.hostname} 上新建任务', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: cwdController,
                decoration: InputDecoration(
                  labelText: '项目路径 (cwd)',
                  hintText: host.os == 'win32' ? r'C:\dev\my-project' : '/home/user/my-project',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: promptController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '初始指令',
                  hintText: '描述要让 omp 执行的任务...',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: availableRoles.map((role) {
                  return ChoiceChip(
                    label: Text(role),
                    selected: modelRole == role,
                    onSelected: (_) => setModalState(() => modelRole = role),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    final cwd = cwdController.text.trim();
                    if (cwd.isEmpty) return;
                    ref.read(wsControllerProvider.notifier).createSession(
                          cwd: cwd,
                          modelRole: modelRole,
                          initialPrompt: promptController.text.trim(),
                        );
                    Navigator.pop(ctx);
                    ref.invalidate(sessionsProvider);
                  },
                  child: const Text('启动 omp 会话'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hostsState = ref.watch(hostsProvider);
    final activeHost = hostsState.activeHost;
    final wsState = ref.watch(wsControllerProvider);

    if (hostsState.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (activeHost == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.hub_rounded, size: 56, color: AppTheme.accent),
                const SizedBox(height: 16),
                Text('还没有配对的宿主机', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  '在 Win11 / macOS / Linux 上启动 omp-bridge 并连接 Tailscale，然后配对即可远程管理。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('配对宿主机'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const PairHostScreen()),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final sessionsAsync = ref.watch(sessionsProvider);
    final rolesAsync = ref.watch(modelRolesProvider);
    final modelRoles = (rolesAsync.valueOrNull ?? const {'default': ''}).keys.toList();

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openHostSwitcher(context, hostsState),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: wsState.connected ? AppTheme.running : AppTheme.needsYou,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(_osIcon(activeHost.os), size: 18, color: Colors.white70),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    activeHost.hostname,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Token 统计',
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const StatsScreen()),
            ),
          ),
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(sessionsProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add_rounded),
        label: const Text('新建任务'),
        onPressed: () => _openNewSessionDialog(
          context,
          activeHost,
          modelRoles.isEmpty ? const ['default'] : modelRoles,
        ),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _buildFilterChip('All', _DashboardFilter.all),
                const SizedBox(width: 8),
                _buildFilterChip(
                  'Needs you',
                  _DashboardFilter.needsYou,
                  highlightColor: AppTheme.needsYou,
                ),
                const SizedBox(width: 8),
                _buildFilterChip('Running', _DashboardFilter.running, highlightColor: AppTheme.running),
                const SizedBox(width: 8),
                _buildFilterChip('Idle', _DashboardFilter.idle),
              ],
            ),
          ),
          Expanded(
            child: sessionsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_rounded, size: 42, color: AppTheme.danger),
                      const SizedBox(height: 12),
                      Text('无法连接 ${activeHost.hostname}', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text('$err', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => ref.invalidate(sessionsProvider),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (sessions) {
                final filtered = sessions.where((s) {
                  final hasLocalApproval = wsState.pendingApprovals.containsKey(s.sessionId);
                  switch (_filter) {
                    case _DashboardFilter.needsYou:
                      return s.needsYou || hasLocalApproval;
                    case _DashboardFilter.running:
                      return s.status == SessionStatus.running;
                    case _DashboardFilter.idle:
                      return s.status == SessionStatus.idle;
                    case _DashboardFilter.all:
                      return true;
                  }
                }).toList();

                // Pin Needs you items to the top like Antigravity Mobile.
                filtered.sort((a, b) {
                  final aNeeds = a.needsYou || wsState.pendingApprovals.containsKey(a.sessionId) ? 1 : 0;
                  final bNeeds = b.needsYou || wsState.pendingApprovals.containsKey(b.sessionId) ? 1 : 0;
                  if (aNeeds != bNeeds) return bNeeds - aNeeds;
                  return b.updatedAt.compareTo(a.updatedAt);
                });

                if (filtered.isEmpty) {
                  return const Center(
                    child: Text('当前筛选下没有会话', style: TextStyle(color: Colors.white60)),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(sessionsProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final s = filtered[i];
                      final needsYou = s.needsYou || wsState.pendingApprovals.containsKey(s.sessionId);
                      return _SessionCard(
                        session: s,
                        needsYou: needsYou,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ThreadScreen(session: s)),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, _DashboardFilter filter, {Color? highlightColor}) {
    final selected = _filter == filter;
    return FilterChip(
      label: Text(label),
      selected: selected,
      selectedColor: (highlightColor ?? AppTheme.accent).withValues(alpha: 0.22),
      checkmarkColor: highlightColor ?? AppTheme.accent,
      onSelected: (_) => setState(() => _filter = filter),
    );
  }
}

class _SessionCard extends StatelessWidget {
  final SessionSummary session;
  final bool needsYou;
  final VoidCallback onTap;

  const _SessionCard({
    required this.session,
    required this.needsYou,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = needsYou
        ? AppTheme.needsYou
        : session.status == SessionStatus.running
            ? AppTheme.running
            : session.status == SessionStatus.error
                ? AppTheme.danger
                : Colors.white54;
    final statusLabel = needsYou
        ? 'Needs you'
        : session.status == SessionStatus.running
            ? 'Running'
            : session.status == SessionStatus.error
                ? 'Error'
                : 'Idle';
    final updated = DateFormat('MM/dd HH:mm').format(session.updatedAt.toLocal());

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: needsYou ? AppTheme.needsYou.withValues(alpha: 0.7) : AppTheme.border,
          width: needsYou ? 1.4 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceRaised,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(session.modelRole, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                  ),
                  const Spacer(),
                  Text(updated, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                session.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              if (session.cwd.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  session.cwd,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
