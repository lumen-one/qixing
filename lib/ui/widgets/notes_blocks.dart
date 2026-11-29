import 'package:flutter/material.dart';

import '../../application/notes_markdown.dart';
import '../theme.dart';

/// 一块正文长什么样（灵感页只读态与速记页共用）。
///
/// 解析在 `parseNotesMarkdown`，这里只管样式：两边同一套段落渲染，才不会出现
/// "同一段文字在灵感页是标题、在速记里是正文"这种事。

class NotesBlockView extends StatelessWidget {
  final NotesBlock block;

  const NotesBlockView({super.key, required this.block});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final type = theme.textTheme;
    final body = (type.bodyMedium ?? const TextStyle(fontSize: 13))
        .copyWith(height: 1.6);
    final muted = scheme.onSurfaceVariant;

    switch (block.kind) {
      case NotesBlockKind.heading:
        final style = notesHeadingStyle(type, block.level)
            .copyWith(color: block.level >= 4 ? muted : null);
        return Text.rich(_rich(block.spans, style, scheme, type));

      case NotesBlockKind.bullet:
      case NotesBlockKind.ordered:
        final marker =
            block.kind == NotesBlockKind.ordered ? '${block.number}.' : '•';
        return Padding(
          padding: EdgeInsets.only(left: 14.0 * block.level),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(marker, style: body.copyWith(color: muted)),
              const SizedBox(width: 7),
              Expanded(
                child: Text.rich(_rich(block.spans, body, scheme, type)),
              ),
            ],
          ),
        );

      case NotesBlockKind.quote:
        return Container(
          margin: EdgeInsets.only(left: 14.0 * block.level),
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: scheme.outlineVariant, width: 3),
            ),
          ),
          child: Text.rich(
              _rich(block.spans, body.copyWith(color: muted), scheme, type)),
        );

      case NotesBlockKind.code:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(2),
          ),
          // 代码不折行：面板最窄 240，硬折会把缩进切断，横滑更接近原样
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              block.spans.map((s) => s.text).join(),
              style: (type.bodySmall ?? body).copyWith(
                fontFamily: 'monospace',
                fontFamilyFallback: _monoFallback,
                height: 1.5,
              ),
            ),
          ),
        );

      case NotesBlockKind.paragraph:
        return Text.rich(_rich(block.spans, body, scheme, type));
    }
  }
}

const _monoFallback = ['Consolas', 'Courier New', 'DejaVu Sans Mono'];

TextSpan _rich(
  List<NotesSpan> spans,
  TextStyle base,
  ColorScheme scheme,
  TextTheme type,
) =>
    TextSpan(
      style: base,
      children: [
        for (final sp in spans)
          TextSpan(text: sp.text, style: _spanStyle(sp, base, scheme, type)),
      ],
    );

/// 单段的附加样式。返回 null = 沿用块的底色（普通文字）。
///
/// 行内代码跟着 caption 档走，不按比例缩正文——缩出来是 11.96，又成了半档。
TextStyle? _spanStyle(
    NotesSpan span, TextStyle base, ColorScheme scheme, TextTheme type) {
  final codeSize = type.bodySmall?.fontSize ?? 12;
  switch (span.style) {
    case NotesSpanStyle.plain:
      return null;
    case NotesSpanStyle.bold:
      return const TextStyle(fontWeight: FontWeight.w700);
    case NotesSpanStyle.italic:
      return const TextStyle(fontStyle: FontStyle.italic);
    case NotesSpanStyle.boldItalic:
      return const TextStyle(
          fontWeight: FontWeight.w700, fontStyle: FontStyle.italic);
    case NotesSpanStyle.strike:
      return TextStyle(
        decoration: TextDecoration.lineThrough,
        decorationColor: base.color?.withValues(alpha: 0.55),
      );
    case NotesSpanStyle.code:
      return TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: _monoFallback,
        fontSize: codeSize,
        backgroundColor: scheme.onSurface.withValues(alpha: 0.06),
      );
    case NotesSpanStyle.link:
      return TextStyle(
        color: AppColors.primary,
        decoration: TextDecoration.underline,
        decorationColor: AppColors.primary.withValues(alpha: 0.45),
      );
  }
}

/// 小块标题的档位：h1–h3 取 title / subhead / body1，h4 往下与正文同档。
///
/// 展示态（[NotesBlockView]）与速记编辑态（`_HeadingTextController`）都读这一处：
/// 各写一套倍率的话，存盘前后同一行字会跳一号——倍率乘出来是 18.85 / 16.64，
/// 和六档里的 20 / 16 对不上。
TextStyle notesHeadingStyle(TextTheme type, int level) {
  final body = type.bodyMedium ?? const TextStyle(fontSize: 13);
  return switch (level) {
    1 => (type.titleLarge ?? body).copyWith(fontWeight: FontWeight.w700),
    2 => (type.titleMedium ?? body).copyWith(fontWeight: FontWeight.w700),
    3 => (type.titleSmall ?? body).copyWith(fontWeight: FontWeight.w700),
    _ => body.copyWith(fontWeight: FontWeight.w600),
  };
}
