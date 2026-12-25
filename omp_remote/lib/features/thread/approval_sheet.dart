import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/theme.dart';

class ApprovalSheet extends StatefulWidget {
  final PendingApproval approval;
  final void Function({String? decision, List<String>? selectedOptions, String? text}) onSubmit;

  const ApprovalSheet({
    super.key,
    required this.approval,
    required this.onSubmit,
  });

  @override
  State<ApprovalSheet> createState() => _ApprovalSheetState();
}

class _ApprovalSheetState extends State<ApprovalSheet> {
  final Set<String> _selected = {};
  final TextEditingController _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  bool get _showTextField {
    final kind = widget.approval.kind;
    return kind == 'text' || kind == 'choice';
  }

  bool get _isConfirm {
    return widget.approval.kind == 'confirm';
  }

  bool get _isChoice {
    return widget.approval.kind == 'choice';
  }

  String get _submitLabel {
    switch (widget.approval.kind) {
      case 'choice':
        return '确认';
      case 'confirm':
        return '允许';
      case 'text':
        return '提交';
      default:
        return '批准并继续';
    }
  }

  String get _cancelLabel {
    return widget.approval.kind == 'approval' || widget.approval.kind == 'confirm' ? '拒绝' : '取消';
  }

  void _toggleOption(String option) {
    setState(() {
      if (widget.approval.multi) {
        if (_selected.contains(option)) {
          _selected.remove(option);
        } else {
          _selected.add(option);
        }
      } else {
        _selected
          ..clear()
          ..add(option);
      }
    });
  }

  bool get _canSubmit {
    final approval = widget.approval;
    if (approval.kind == 'choice' && approval.options.isNotEmpty) {
      return _selected.isNotEmpty || _textController.text.trim().isNotEmpty;
    }
    if (approval.kind == 'text') {
      return _textController.text.trim().isNotEmpty;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final approval = widget.approval;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.pan_tool_rounded, color: AppTheme.needsYou, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    approval.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            if (approval.detail.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: SelectableText(
                  approval.detail,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Colors.white),
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (approval.options.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: approval.options.map((opt) {
                  final selected = _selected.contains(opt);
                  if (approval.multi) {
                    return FilterChip(
                      label: Text(opt),
                      selected: selected,
                      onSelected: (_) => _toggleOption(opt),
                    );
                  }
                  return ChoiceChip(
                    label: Text(opt),
                    selected: selected,
                    onSelected: (_) => _toggleOption(opt),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
            ],
            if (_showTextField) ...[
              TextField(
                controller: _textController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: approval.placeholder.isNotEmpty
                      ? approval.placeholder
                      : _isChoice
                          ? '也可以输入自定义回答...'
                          : '输入补充说明或回答...',
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: AppTheme.danger),
                    onPressed: () {
                      widget.onSubmit(decision: 'deny');
                      Navigator.pop(context);
                    },
                    child: Text(_cancelLabel),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.running,
                      foregroundColor: Colors.black,
                      disabledBackgroundColor: AppTheme.border,
                      disabledForegroundColor: Colors.white54,
                    ),
                    onPressed: _canSubmit
                        ? () {
                            final text = _textController.text.trim();
                            widget.onSubmit(
                              decision: 'allow',
                              selectedOptions: _selected.isNotEmpty ? _selected.toList() : null,
                              text: text.isNotEmpty ? text : null,
                            );
                            Navigator.pop(context);
                          }
                        : null,
                    child: Text(_submitLabel),
                  ),
                ),
              ],
            ),
            if (_isConfirm) ...[
              const SizedBox(height: 8),
              const Text(
                '选择“允许”确认，选择“拒绝”取消。',
                style: TextStyle(fontSize: 11, color: Colors.white54),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
