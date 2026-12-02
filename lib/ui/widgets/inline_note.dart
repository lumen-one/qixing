import 'dart:async';

import 'package:flutter/material.dart';

/// 一行原地编辑的日签（`app-home.md`『首页』/『当天详情』）。
///
/// 展示态是一行 13px 文本；点一下变成单行输入框，**失焦或回车落盘**，空 = 删。
/// 不弹 sheet、不受 22:00 限制——那个门槛只属于面板今天页那一行。
///
/// [initial] 是外部真值：非编辑态收到新值就换掉；编辑态**不覆盖**用户正在敲的字
/// （两个引擎同时写时，后写者胜，但至少不在他打字时抽走光标）。
class InlineNote extends StatefulWidget {
  final String initial;
  final String placeholder;
  final Future<void> Function(String text) onSave;

  /// 展示与编辑时的正文样式。
  final TextStyle? style;

  /// 空白时叠加到正文样式上的提示样式，用于展示与编辑。
  final TextStyle? placeholderStyle;

  /// 最多几行。首页今天卡那句话给 3 行（它是这一屏的主语），其余地方单行。
  final int maxLines;

  const InlineNote({
    super.key,
    required this.initial,
    required this.placeholder,
    required this.onSave,
    this.style,
    this.placeholderStyle,
    this.maxLines = 1,
  });

  @override
  State<InlineNote> createState() => _InlineNoteState();
}

class _InlineNoteState extends State<InlineNote> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initial);
  final FocusNode _focus = FocusNode();
  bool _editing = false;
  bool _committing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant InlineNote oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing && widget.initial != oldWidget.initial) {
      _text.text = widget.initial;
    }
  }

  @override
  void dispose() {
    // 路由退场时焦点会先丢一次，正常路径已经落过盘；这里兜的是"没来得及失焦就被拆"。
    if (_editing) {
      final text = _text.text.trim();
      if (text != widget.initial.trim()) {
        unawaited(widget.onSave(text));
      }
    }
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) unawaited(_commit());
  }

  void _startEdit() {
    if (_editing) return;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _text.selection =
          TextSelection.collapsed(offset: _text.text.length);
    });
  }

  Future<void> _commit() async {
    if (!_editing || _committing) return;
    _committing = true;
    final text = _text.text.trim();
    setState(() => _editing = false);
    _focus.unfocus();
    if (text != widget.initial.trim()) {
      await widget.onSave(text);
    }
    _committing = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = widget.style ??
        theme.textTheme.bodyMedium?.copyWith(fontSize: 13);
    final placeholderStyle = widget.placeholderStyle;
    final hintStyle = placeholderStyle == null
        ? null
        : (base ?? const TextStyle()).merge(placeholderStyle);
    if (_editing) {
      return TextField(
        controller: _text,
        focusNode: _focus,
        minLines: 1,
        maxLines: widget.maxLines,
        autofocus: true,
        textInputAction: TextInputAction.done,
        style: base,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          hintText: widget.placeholder,
          hintStyle: hintStyle,
        ),
        onSubmitted: (_) => unawaited(_commit()),
        onTapOutside: (_) => unawaited(_commit()),
      );
    }
    final empty = _text.text.trim().isEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: _startEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          empty ? widget.placeholder : _text.text,
          maxLines: widget.maxLines,
          overflow: TextOverflow.ellipsis,
          style: empty
              ? hintStyle ?? base?.copyWith(color: theme.colorScheme.onSurfaceVariant)
              : base,
        ),
      ),
    );
  }
}
