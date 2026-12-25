import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../providers/bridge_providers.dart';
import '../../providers/theme_provider.dart';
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
    final c = context.appColors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('切换宿主机', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 14),
              for (final host in hostsState.hosts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: host.hostId == hostsState.activeHost?.hostId
                          ? c.accentSoft
                          : c.surfaceRaised,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: host.hostId == hostsState.activeHost?.hostId
                            ? c.accent.withValues(alpha: 0.45)
                            : c.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: c.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(_osIcon(host.os), color: c.accent, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                host.hostname,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${host.osLabel} · ${host.baseUrl}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: c.textTertiary),
                              ),
                            ],
                          ),
                        ),
                        if (host.hostId == hostsState.activeHost?.hostId)
                          Icon(Icons.check_circle_rounded, color: c.running, size: 22)
                        else
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, size: 20),
                            onPressed: () {
                              ref.read(hostsProvider.notifier).removeHost(host.hostId);
                              Navigator.pop(ctx);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('配对新宿主机'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const PairHostScreen()),
                    );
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
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final c = ctx.appColors;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('在 ${host.hostname} 上新建任务',
                    style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 14),
                TextField(
                  controller: cwdController,
                  decoration: InputDecoration(
                    labelText: '项目路径 (cwd)',
                    prefixIcon: const Icon(Icons.folder_outlined, size: 20),
                    hintText:
                        host.os == 'win32' ? r'C:\dev\my-project' : '/home/user/my-project',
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
                const SizedBox(height: 14),
                Text('模型角色', style: TextStyle(fontSize: 12, color: c.textSecondary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: availableRoles.map((role) {
                    return ChoiceChip(
                      label: Text(role),
                      selected: modelRole == role,
                      onSelected: (_) => setModalState(() => modelRole = role),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('启动 omp 会话'),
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
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hostsState = ref.watch(hostsProvider);
    final activeHost = hostsState.activeHost;
    final wsState = ref.watch(wsControllerProvider);
    final c = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (hostsState.loading) {
      return AppBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (activeHost == null) {
      return AppBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: GlassPanel(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Icon(Icons.hub_rounded, size: 32, color: c.accent),
                      ),
                      const SizedBox(height: 18),
                      Text('还没有配对的宿主机', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      Text(
                        '在 Win11 / macOS / Linux 上启动 omp-bridge 并连接 Tailscale，然后配对即可远程管理。',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.textSecondary, fontSize: 13.5, height: 1.5),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          label: const Text('配对宿主机'),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const PairHostScreen()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final sessionsAsync = ref.watch(sessionsProvider);
    final rolesAsync = ref.watch(modelRolesProvider);
    final modelRoles = (rolesAsync.valueOrNull ?? const {'default': ''}).keys.toList();

    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          titleSpacing: 16,
          title: GestureDetector(
            onTap: () => _openHostSwitcher(context, hostsState),
            child: GlassPanel(
              radius: 999,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              shadow: false,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: wsState.connected ? c.running : c.needsYou,
                      boxShadow: [
                        BoxShadow(
                          color: (wsState.connected ? c.running : c.needsYou)
                              .withValues(alpha: 0.5),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(_osIcon(activeHost.os), size: 17, color: c.textSecondary),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      activeHost.hostname,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: c.textPrimary),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 19, color: c.textSecondary),
                ],
              ),
            ),
          ),
          actions: [
            IconButton(
              tooltip: isDark ? '切换浅色模式' : '切换深色模式',
              icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
              onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
            ),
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
            const SizedBox(width: 4),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openNewSessionDialog(
            context,
            activeHost,
            modelRoles.isEmpty ? const ['default'] : modelRoles,
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('新建任务'),
        ),
        body: Column(
          children: [
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                children: [
                  _buildFilterChip(context, '全部', _DashboardFilter.all),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    context,
                    '需要你',
                    _DashboardFilter.needsYou,
                    highlightColor: c.needsYou,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    context,
                    '运行中',
                    _DashboardFilter.running,
                    highlightColor: c.running,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(context, '空闲', _DashboardFilter.idle),
                ],
              ),
            ),
            Expanded(
              child: sessionsAsync.when(
                loading: () => Center(child: CircularProgressIndicator(color: c.accent)),
                error: (err, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: GlassPanel(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.cloud_off_rounded, size: 40, color: c.danger),
                          const SizedBox(height: 12),
                          Text('无法连接 ${activeHost.hostname}',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 6),
                          Text(
                            '$err',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: c.textSecondary, fontSize: 12),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton(
                            onPressed: () => ref.invalidate(sessionsProvider),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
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

                  filtered.sort((a, b) {
                    final aNeeds =
                        a.needsYou || wsState.pendingApprovals.containsKey(a.sessionId) ? 1 : 0;
                    final bNeeds =
                        b.needsYou || wsState.pendingApprovals.containsKey(b.sessionId) ? 1 : 0;
                    if (aNeeds != bNeeds) return bNeeds - aNeeds;
                    return b.updatedAt.compareTo(a.updatedAt);
                  });

                  if (filtered.isEmpty) {
                    return Center(
                      child: GlassPanel(
                        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.inbox_rounded, size: 34, color: c.textTertiary),
                            const SizedBox(height: 10),
                            Text('当前筛选下没有会话',
                                style: TextStyle(color: c.textSecondary, fontSize: 13.5)),
                          ],
                        ),
                      ),
                    );
                  }

                  return RefreshIndicator(
                    onRefresh: () async => ref.invalidate(sessionsProvider),
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 112),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (_, i) {
                        final s = filtered[i];
                        final needsYou =
                            s.needsYou || wsState.pendingApprovals.containsKey(s.sessionId);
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
      ),
    );
  }

  Widget _buildFilterChip(
    BuildContext context,
    String label,
    _DashboardFilter filter, {
    Color? highlightColor,
  }) {
    final c = context.appColors;
    return GlassPill(
      label: label,
      selected: _filter == filter,
      highlight: highlightColor ?? c.accent,
      onTap: () => setState(() => _filter = filter),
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
    final c = context.appColors;
    final statusColor = needsYou
        ? c.needsYou
        : session.status == SessionStatus.running
            ? c.running
            : session.status == SessionStatus.error
                ? c.danger
                : c.textTertiary;
    final statusLabel = needsYou
        ? '需要你'
        : session.status == SessionStatus.running
            ? '运行中'
            : session.status == SessionStatus.error
                ? '出错'
                : '空闲';
    final updated = DateFormat('MM/dd HH:mm').format(session.updatedAt.toLocal());

    return GlassPanel(
      radius: 24,
      padding: EdgeInsets.zero,
      color: needsYou ? c.needsYou.withValues(alpha: 0.10) : null,
      borderColor: needsYou ? c.needsYou.withValues(alpha: 0.55) : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: c.surfaceRaised,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.border),
                      ),
                      child: Text(
                        session.modelRole,
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      updated,
                      style: TextStyle(fontSize: 11, color: c.textTertiary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  session.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                    color: c.textPrimary,
                  ),
                ),
                if (session.cwd.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.folder_outlined, size: 13, color: c.textTertiary),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          session.cwd,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.textTertiary),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
