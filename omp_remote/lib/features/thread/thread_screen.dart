import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../providers/bridge_providers.dart';
import 'approval_sheet.dart';

class ThreadScreen extends ConsumerStatefulWidget {
  final SessionSummary session;

  const ThreadScreen({super.key, required this.session});

  @override
  ConsumerState<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends ConsumerState<ThreadScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<SessionEntry> _entries = [];
  bool _loading = true;
  String? _error;
  late String _modelRole;

  @override
  void initState() {
    super.initState();
    _modelRole = widget.session.modelRole;
    ref.read(wsControllerProvider.notifier).subscribeSession(widget.session.sessionId);
    ref.listenManual<int>(
      wsControllerProvider.select((s) => s.resyncCounter),
      (previous, next) {
        if (previous != next && mounted) _loadEntries(silent: true);
      },
    );
    ref.listenManual<String?>(
      wsControllerProvider.select((s) => s.error),
      (previous, next) {
        if (next == null || next.isEmpty) return;
        ref.read(wsControllerProvider.notifier).clearError();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(next)));
      },
    );
    _loadEntries();
  }

  @override
  void dispose() {
    ref.read(wsControllerProvider.notifier).unsubscribeSession(widget.session.sessionId);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadEntries({bool silent = false}) async {
    final api = ref.read(bridgeApiProvider);
    if (api == null) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final entries = await api.getEntries(widget.session.sessionId, limit: 200);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _send() {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    ref.read(wsControllerProvider.notifier).sendPrompt(
          widget.session.sessionId,
          text,
          modelRole: _modelRole,
        );
    setState(() {
      _entries.add(
        SessionEntry(
          id: 'local_${DateTime.now().microsecondsSinceEpoch}',
          index: _entries.length,
          kind: 'message',
          role: 'user',
          content: text,
          timestamp: DateTime.now(),
        ),
      );
      _inputController.clear();
    });
  }

  void _openApprovalSheet(PendingApproval approval) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ApprovalSheet(
        approval: approval,
        onSubmit: ({decision, selectedOptions, text}) {
          ref.read(wsControllerProvider.notifier).respondApproval(
                approval,
                decision: decision,
                selectedOptions: selectedOptions,
                text: text,
              );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wsState = ref.watch(wsControllerProvider);
    final pendingApproval = wsState.pendingApprovals[widget.session.sessionId];
    final streamText = wsState.streamingBuffers[widget.session.sessionId] ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.session.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
            if (widget.session.cwd.isNotEmpty)
              Text(
                widget.session.cwd,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white54),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '中止当前轮次',
            icon: const Icon(Icons.stop_circle_outlined, color: AppTheme.danger),
            onPressed: () => ref.read(wsControllerProvider.notifier).abortSession(widget.session.sessionId),
          ),
          IconButton(
            tooltip: '刷新记录',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _loadEntries(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (pendingApproval != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.needsYou.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.needsYou),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pan_tool_rounded, color: AppTheme.needsYou, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pendingApproval.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.needsYou,
                      foregroundColor: Colors.black,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _openApprovalSheet(pendingApproval),
                    child: const Text('处理'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('加载失败：$_error'))
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                        itemCount: _entries.length + (streamText.isNotEmpty ? 1 : 0),
                        itemBuilder: (_, i) {
                          if (i == _entries.length) {
                            return _MessageBubble(role: 'assistant', content: streamText, isStreaming: true);
                          }
                          final entry = _entries[i];
                          if (entry.kind == 'tool_call' || entry.kind == 'tool_result') {
                            return _ToolCollapseCard(entry: entry);
                          }
                          return _MessageBubble(
                            role: entry.role ?? entry.kind,
                            content: entry.content.isEmpty ? '[${entry.kind}]' : entry.content,
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: const BoxDecoration(
                color: AppTheme.surface,
                border: Border(top: BorderSide(color: AppTheme.border)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Text('模型角色：', style: TextStyle(fontSize: 12, color: Colors.white60)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: ['default', 'smol', 'slow', 'plan'].map((role) {
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(role, style: const TextStyle(fontSize: 11)),
                                  visualDensity: VisualDensity.compact,
                                  selected: _modelRole == role,
                                  onSelected: (_) => setState(() => _modelRole = role),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          minLines: 1,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            hintText: '给 omp 发送指令...',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        icon: const Icon(Icons.arrow_upward_rounded),
                        onPressed: _send,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final String role;
  final String content;
  final bool isStreaming;

  const _MessageBubble({
    required this.role,
    required this.content,
    this.isStreaming = false,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = role == 'user';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.88),
        decoration: BoxDecoration(
          color: isUser ? AppTheme.accent.withValues(alpha: 0.2) : AppTheme.surfaceRaised,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isStreaming
                ? AppTheme.running.withValues(alpha: 0.7)
                : isUser
                    ? AppTheme.accent.withValues(alpha: 0.45)
                    : AppTheme.border,
          ),
        ),
        child: isUser
            ? SelectableText(content)
            : MarkdownBody(
                data: content,
                selectable: true,
              ),
      ),
    );
  }
}

class _ToolCollapseCard extends StatelessWidget {
  final SessionEntry entry;

  const _ToolCollapseCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: ExpansionTile(
        dense: true,
        leading: Icon(
          entry.kind == 'tool_call' ? Icons.build_rounded : Icons.check_circle_outline_rounded,
          size: 16,
          color: Colors.white60,
        ),
        title: Text(entry.kind, style: const TextStyle(fontSize: 12, color: Colors.white70)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: SelectableText(
              entry.content,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}
