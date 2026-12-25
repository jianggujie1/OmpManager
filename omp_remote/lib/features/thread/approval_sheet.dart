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
                  return FilterChip(
                    label: Text(opt),
                    selected: selected,
                    onSelected: (v) => setState(() {
                      if (v) {
                        _selected.add(opt);
                      } else {
                        _selected.remove(opt);
                      }
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
            ],
            if (approval.kind == 'text') ...[
              TextField(
                controller: _textController,
                decoration: const InputDecoration(hintText: '输入补充说明或回答...'),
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
                    child: const Text('拒绝'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppTheme.running, foregroundColor: Colors.black),
                    onPressed: () {
                      widget.onSubmit(
                        decision: 'allow',
                        selectedOptions: _selected.isNotEmpty ? _selected.toList() : null,
                        text: _textController.text.trim().isNotEmpty ? _textController.text.trim() : null,
                      );
                      Navigator.pop(context);
                    },
                    child: const Text('批准并继续'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
