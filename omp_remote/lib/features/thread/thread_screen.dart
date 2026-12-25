import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/models.dart';
import '../../core/rich_content.dart';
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
  String? _switchingRole;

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
      final visible = entries
          .where((e) =>
              e.kind == 'message' &&
              (e.role == 'user' || e.role == 'assistant') &&
              (e.content.trim().isNotEmpty || e.images.isNotEmpty))
          .toList();
      setState(() {
        _entries = visible;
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

  Future<void> _switchModelRole(String role, String currentRole) async {
    if (role == currentRole || _switchingRole != null) return;
    setState(() => _switchingRole = role);
    final error = await ref
        .read(wsControllerProvider.notifier)
        .setModelRole(widget.session.sessionId, role);
    if (!mounted) return;
    setState(() {
      _switchingRole = null;
      if (error == null) _modelRole = role;
    });
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  void _openApprovalSheet(PendingApproval approval) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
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
    final host = ref.watch(activeHostProvider);
    final c = context.appColors;
    final rolesMap = ref.watch(modelRolesProvider).valueOrNull ?? const {'default': ''};
    final roles = rolesMap.keys.toList();
    if (roles.isEmpty) roles.add('default');
    final currentRole = roles.contains(_modelRole)
        ? _modelRole
        : (roles.contains('default') ? 'default' : roles.first);

    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          titleSpacing: 4,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.session.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: c.textPrimary),
              ),
              if (widget.session.cwd.isNotEmpty)
                Text(
                  widget.session.cwd,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: c.textTertiary),
                ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: '中止当前轮次',
              icon: Icon(Icons.stop_circle_outlined, color: c.danger),
              onPressed: () =>
                  ref.read(wsControllerProvider.notifier).abortSession(widget.session.sessionId),
            ),
            IconButton(
              tooltip: '刷新记录',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => _loadEntries(),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            if (pendingApproval != null)
              GlassPanel(
                margin: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                radius: 20,
                color: c.needsYou.withValues(alpha: 0.12),
                borderColor: c.needsYou.withValues(alpha: 0.5),
                child: Row(
                  children: [
                    Icon(Icons.pan_tool_rounded, color: c.needsYou, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        pendingApproval.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w600, color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.needsYou,
                        foregroundColor: c.onAccent,
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(58, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: () => _openApprovalSheet(pendingApproval),
                      child: const Text('处理'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: c.accent))
                  : _error != null
                      ? Center(child: Text('加载失败：$_error', style: TextStyle(color: c.textSecondary)))
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
                        itemCount: _entries.length + (streamText.isNotEmpty ? 1 : 0),
                        itemBuilder: (_, i) {
                          if (i == _entries.length) {
                            return _MessageBubble(
                              role: 'assistant',
                              content: streamText,
                              isStreaming: true,
                              sessionId: widget.session.sessionId,
                              baseUrl: host?.baseUrl,
                              token: host?.token,
                            );
                          }
                          final entry = _entries[i];
                          return _MessageBubble(
                            role: entry.role ?? 'assistant',
                            content: entry.content,
                            images: entry.images,
                            sessionId: widget.session.sessionId,
                            baseUrl: host?.baseUrl,
                            token: host?.token,
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: GlassPanel(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              radius: 26,
              color: c.glassStrong,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tune_rounded, size: 15, color: c.textTertiary),
                      const SizedBox(width: 5),
                      Text('模型角色', style: TextStyle(fontSize: 12, color: c.textTertiary)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: roles.map((role) {
                              final modelSpec = rolesMap[role] ?? '';
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Tooltip(
                                  message: modelSpec.isEmpty ? role : '$role · $modelSpec',
                                  child: ChoiceChip(
                                    label: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_switchingRole == role) ...[
                                          SizedBox(
                                            width: 10,
                                            height: 10,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.5,
                                              color: c.accent,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(role, style: const TextStyle(fontSize: 11.5)),
                                      ],
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    selected: currentRole == role,
                                    onSelected: _switchingRole != null
                                        ? null
                                        : (_) => _switchModelRole(role, currentRole),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          minLines: 1,
                          maxLines: 4,
                          style: TextStyle(fontSize: 14.5, color: c.textPrimary),
                          decoration: InputDecoration(
                            hintText: '给 omp 发送指令...',
                            hintStyle: TextStyle(color: c.textTertiary, fontSize: 14),
                            isDense: true,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.accent,
                          boxShadow: [
                            BoxShadow(
                              color: c.accent.withValues(alpha: 0.35),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: IconButton(
                          tooltip: '发送',
                          icon: Icon(Icons.arrow_upward_rounded, color: c.onAccent, size: 20),
                          onPressed: _send,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _ImageItem {
  final String url;
  final String label;
  final bool needsAuth;

  const _ImageItem({required this.url, required this.label, required this.needsAuth});
}

class _MessageBubble extends StatelessWidget {
  final String role;
  final String content;
  final bool isStreaming;
  final List<SessionEntryImage> images;
  final String sessionId;
  final String? baseUrl;
  final String? token;

  const _MessageBubble({
    required this.role,
    required this.content,
    this.isStreaming = false,
    this.images = const [],
    required this.sessionId,
    this.baseUrl,
    this.token,
  });

  String get _cleanBase => (baseUrl ?? '').replaceAll(RegExp(r'/+$'), '');

  Map<String, String>? get _authHeaders =>
      (token != null && token!.isNotEmpty) ? {'Authorization': 'Bearer $token'} : null;

  String? _blobUrl(String blobId) {
    if (_cleanBase.isEmpty || blobId.isEmpty) return null;
    return '$_cleanBase/api/blobs/${Uri.encodeComponent(blobId)}';
  }

  String? _assetUrl(String path) {
    if (_cleanBase.isEmpty || path.isEmpty) return null;
    return '$_cleanBase/api/sessions/${Uri.encodeComponent(sessionId)}/asset'
        '?path=${Uri.encodeQueryComponent(path)}';
  }

  void _copyText(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制：$text'), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _openUrl(BuildContext context, String href) async {
    final uri = Uri.tryParse(href);
    if (uri == null) return;
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法打开链接：$href')),
      );
    }
  }

  void _handleLinkTap(BuildContext context, String? href) {
    if (href == null) return;
    final value = href.trim();
    if (value.isEmpty) return;
    if (isHttpUrl(value) || value.startsWith('mailto:') || value.startsWith('tel:')) {
      _openUrl(context, value);
    } else if (value.startsWith('#')) {
      return;
    } else {
      _copyText(context, value);
    }
  }

  Widget _imageWidget(String url, Map<String, String>? headers, {BoxFit fit = BoxFit.cover}) {
    return Image.network(
      url,
      headers: headers,
      fit: fit,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: context.appColors.accent),
          ),
        );
      },
      errorBuilder: (context, _, __) => Container(
        color: context.appColors.surfaceRaised,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(8),
        child: Icon(Icons.broken_image_outlined, color: context.appColors.textTertiary, size: 26),
      ),
    );
  }

  void _openImageViewer(BuildContext context, _ImageItem item) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) {
        final c = dialogContext.appColors;
        return Dialog(
        backgroundColor: c.surface,
        insetPadding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InteractiveViewer(
                maxScale: 4,
                child: _imageWidget(
                  item.url,
                  item.needsAuth ? _authHeaders : null,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: c.textSecondary),
                    ),
                  ),
                  IconButton(
                    tooltip: '复制',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () => _copyText(context, item.label),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(dialogContext),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      },
    );
  }

  Widget _buildMarkdownImage(BuildContext context, MarkdownImageConfig config) {
    final c = context.appColors;
    final raw = config.uri.toString();
    if (raw.startsWith('data:')) {
      return Icon(Icons.image_outlined, color: c.textTertiary);
    }
    final external = isHttpUrl(raw);
    final url = external ? raw : _assetUrl(raw);
    if (url == null || url.isEmpty) {
      return Icon(Icons.broken_image_outlined, color: c.textTertiary);
    }
    final item = _ImageItem(url: url, label: config.alt?.isNotEmpty == true ? config.alt! : raw, needsAuth: !external);
    return GestureDetector(
      onTap: () => _openImageViewer(context, item),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: config.height ?? 320, maxWidth: double.infinity),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: _imageWidget(url, external ? null : _authHeaders, fit: BoxFit.contain),
        ),
      ),
    );
  }

  List<_ImageItem> _collectImages(RichContent? rich) {
    final items = <_ImageItem>[];
    final seen = <String>{};
    for (final image in images) {
      final url = _blobUrl(image.blobId);
      if (url == null || !seen.add(url)) continue;
      items.add(_ImageItem(url: url, label: '图片附件', needsAuth: true));
    }
    if (rich != null) {
      for (final path in rich.imagePaths) {
        final url = _assetUrl(path);
        if (url == null || !seen.add(url)) continue;
        items.add(_ImageItem(url: url, label: path, needsAuth: true));
      }
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final isUser = role == 'user';
    final rich = isUser ? null : extractRichContent(content);
    final imageItems = _collectImages(rich);

    final c = context.appColors;
    final markdownStyle = MarkdownStyleSheet(
      p: TextStyle(color: c.textPrimary, fontSize: 14.5, height: 1.55),
      a: TextStyle(color: c.accent, decoration: TextDecoration.underline, decorationColor: c.accent),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: 12,
        color: c.textPrimary,
        backgroundColor: c.codeBg,
      ),
      codeblockDecoration: BoxDecoration(
        color: c.codeBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      blockquoteDecoration: BoxDecoration(
        color: c.codeBg,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: c.accent, width: 3)),
      ),
      tableBorder: TableBorder.all(color: c.border, width: 0.6),
      tableCellsPadding: const EdgeInsets.all(6),
    );

    final bubbleContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (content.trim().isNotEmpty)
          isUser
              ? SelectableText(
                  content,
                  style: TextStyle(color: c.onAccent, fontSize: 14.5, height: 1.45),
                )
              : MarkdownBody(
                  data: content,
                  selectable: true,
                  styleSheet: markdownStyle,
                  onTapLink: (text, href, title) => _handleLinkTap(context, href),
                  sizedImageBuilder: (config) => _buildMarkdownImage(context, config),
                ),
            if (imageItems.isNotEmpty) ...[
              if (content.trim().isNotEmpty) const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: imageItems.map((item) {
                  return GestureDetector(
                    onTap: () => _openImageViewer(context, item),
                    onLongPress: () => _copyText(context, item.label),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 112,
                        height: 112,
                        child: _imageWidget(
                          item.url,
                          item.needsAuth ? _authHeaders : null,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            if (rich != null && rich.urls.isNotEmpty) ...[
              if (content.trim().isNotEmpty || imageItems.isNotEmpty) const SizedBox(height: 10),
              const _RichSectionHeader(icon: Icons.link_rounded, label: '链接'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: rich.urls
                    .map((url) => _LinkChip(
                          url: url,
                          onTap: () => _openUrl(context, url),
                          onLongPress: () => _copyText(context, url),
                        ))
                    .toList(),
              ),
            ],
            if (rich != null && rich.files.isNotEmpty) ...[
              if (content.trim().isNotEmpty || imageItems.isNotEmpty || rich.urls.isNotEmpty)
                const SizedBox(height: 10),
              const _RichSectionHeader(icon: Icons.insert_drive_file_outlined, label: '文件'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: rich.files
                    .map((path) => _FileChip(
                          path: path,
                          onTap: () => _copyText(context, path),
                        ))
                    .toList(),
              ),
            ],
      ],
    );

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 28),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.86),
          decoration: BoxDecoration(
            color: c.bubbleUser,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(22),
              topRight: Radius.circular(22),
              bottomLeft: Radius.circular(22),
              bottomRight: Radius.circular(8),
            ),
            border: isStreaming
                ? Border.all(color: c.running.withValues(alpha: 0.8))
                : null,
            boxShadow: [
              BoxShadow(
                color: c.shadow,
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: bubbleContent,
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: GlassPanel(
        margin: const EdgeInsets.only(bottom: 12, right: 22),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        radius: 22,
        color: c.bubbleAssistant,
        borderColor: isStreaming
            ? c.running.withValues(alpha: 0.65)
            : c.glassBorder,
        shadow: false,
        child: bubbleContent,
      ),
    );
  }
}

class _RichSectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;

  const _RichSectionHeader({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: c.textTertiary),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: c.textTertiary, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _LinkChip extends StatelessWidget {
  final String url;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _LinkChip({required this.url, required this.onTap, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final uri = Uri.tryParse(url);
    final host = uri?.host ?? '';
    final path = '${uri?.path ?? ''}${uri?.hasQuery == true ? '?${uri!.query}' : ''}';
    final displayPath = path.isEmpty ? url : path;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Container(
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.open_in_new_rounded, size: 14, color: c.accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          host.isNotEmpty ? host : url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600, color: c.accent),
                        ),
                        if (host.isNotEmpty)
                          Text(
                            displayPath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, color: c.textTertiary),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FileChip extends StatelessWidget {
  final String path;
  final VoidCallback onTap;

  const _FileChip({required this.path, required this.onTap});

  IconData _iconFor(String path) {
    final dot = path.lastIndexOf('.');
    final ext = dot >= 0 ? path.substring(dot + 1).toLowerCase() : '';
    if (isImagePath(path)) return Icons.image_outlined;
    if (['json', 'yaml', 'yml', 'toml', 'xml', 'ini', 'cfg', 'conf'].contains(ext)) {
      return Icons.data_object_rounded;
    }
    if (['md', 'txt', 'rst'].contains(ext)) return Icons.article_outlined;
    if (['pdf'].contains(ext)) return Icons.picture_as_pdf_outlined;
    if (['zip', 'tar', 'gz', '7z', 'rar'].contains(ext)) return Icons.folder_zip_outlined;
    if ([
      'dart', 'ts', 'tsx', 'js', 'jsx', 'mjs', 'cjs', 'py', 'go', 'rs', 'java',
      'kt', 'swift', 'c', 'h', 'cpp', 'hpp', 'cs', 'rb', 'php', 'sh', 'bash',
      'zsh', 'sql', 'html', 'css', 'scss', 'less', 'gradle', 'kts',
    ].contains(ext)) {
      return Icons.code_rounded;
    }
    return Icons.insert_drive_file_outlined;
  }

  String _fileName(String path) {
    final parts = path.split(RegExp(r'[\\/]'));
    return parts.isNotEmpty && parts.last.isNotEmpty ? parts.last : path;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final name = _fileName(path);
    return Tooltip(
      message: path,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Container(
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_iconFor(path), size: 15, color: c.textSecondary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w500, color: c.textPrimary),
                          ),
                          if (name != path)
                            Text(
                              path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: c.textTertiary),
                            ),
                        ],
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
}


