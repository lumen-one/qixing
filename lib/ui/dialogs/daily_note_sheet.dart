import 'package:flutter/material.dart';

import '../app_format.dart';

/// 日签的单行编辑 sheet（面板今日页那一行；App 首页/当天详情是原地编辑，不走它）。
///
/// **关掉就保存**：只有一句话，没有取消按钮——想撤回就把字删空（空 = 没写）。
/// [footer] 留给记录页放"覆盖这一天的记录段"，面板那边不传。
/// [readOnly] 给记录页：App 首页接走书写之后，记录页只读展示这一句（app-home.md）。
Future<void> showDailyNoteSheet(
  BuildContext context, {
  required DateTime day,
  required String initial,
  Future<void> Function(String text)? onSave,
  Widget? footer,
  bool readOnly = false,
}) async {
  // 输入框自己的 controller 归 sheet 管（路由退场动画期间还要重建，提前 dispose
  // 会撞上"used after being disposed"）。这里只接住最后一次输入，关掉之后再存。
  var latest = initial;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _DailyNoteSheet(
      day: day,
      initial: initial,
      footer: footer,
      readOnly: readOnly,
      onChanged: (value) => latest = value,
    ),
  );
  if (readOnly || onSave == null) return;
  final text = latest.trim();
  if (text != initial.trim()) await onSave(text);
}

class _DailyNoteSheet extends StatefulWidget {
  final DateTime day;
  final String initial;
  final Widget? footer;
  final ValueChanged<String> onChanged;
  final bool readOnly;

  const _DailyNoteSheet({
    required this.day,
    required this.initial,
    required this.onChanged,
    this.footer,
    this.readOnly = false,
  });

  @override
  State<_DailyNoteSheet> createState() => _DailyNoteSheetState();
}

class _DailyNoteSheetState extends State<_DailyNoteSheet> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _dayLabel(widget.day),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              if (widget.readOnly)
                Text(
                  widget.initial.trim().isEmpty ? '没写' : widget.initial,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    color: widget.initial.trim().isEmpty
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onSurface,
                  ),
                )
              else
                TextField(
                  controller: _text,
                  autofocus: true,
                  maxLines: 1,
                  textInputAction: TextInputAction.done,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: '今天一句话…',
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: widget.onChanged,
                  onSubmitted: (_) => Navigator.of(context).pop(),
                ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(widget.readOnly ? '关闭' : '完成'),
                ),
              ),
              if (widget.footer != null) ...[
                const SizedBox(height: 2),
                widget.footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 与首页日行同一套读法（`ui/app_format.dart`）：不再自带一份星期表。
String _dayLabel(DateTime d) => '${monthDayLabel(d)} · ${weekdayLabel(d)}';
