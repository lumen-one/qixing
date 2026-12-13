import 'package:flutter/material.dart';

import '../../domain/task.dart';
import '../app_controller.dart';
import '../dialogs/task_detail_sheet.dart';
import '../widgets/task_actions.dart';
import '../widgets/task_selection.dart';
import '../widgets/task_tile.dart';

/// 按日期归档已完成任务，末尾单独显示废弃分类。
///
/// **下拉进回收站**（[panels/trash.md](../../../docs/panels/trash.md)）：与今日页
/// 翻编排、灵感页翻速记同一条手势——滚到顶之后继续往下拉，才翻出回收站覆盖页。
///
/// 分组和排序由 `buildCompletedView` 提供，折叠状态由页面管理。
class CompletedPanel extends StatefulWidget {
  final AppController controller;
  final TaskSelection selection;

  const CompletedPanel({
    super.key,
    required this.controller,
    required this.selection,
  });

  @override
  State<CompletedPanel> createState() => _CompletedPanelState();
}

class _CompletedPanelState extends State<CompletedPanel> {
  static const _earlierPreviewCount = 5;
  bool _earlierExpanded = false;

  AppController get controller => widget.controller;
  TaskSelection get selection => widget.selection;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: selection,
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final view = controller.completedView;
    final abandoned = controller.abandonedTasks;
    final earlierRemainder = view.earlier.skip(_earlierPreviewCount);
    final focusedTaskId = controller.focusedTaskId;
    final focusInRemainder = focusedTaskId != null &&
        earlierRemainder.any((task) => task.id == focusedTaskId);
    final earlierExpanded = _earlierExpanded || focusInRemainder;

    return _withTrashPull(ListView(
      // 空态和内容不足一屏时也能下拉打开回收站。
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 96),
      children: [
        if (view.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Text('还没有完成的事'),
          ),
        if (view.today.isNotEmpty) ...[
          const _GroupHeader('今天'),
          for (final t in view.today) _tile(context, t),
        ],
        if (view.yesterday.isNotEmpty) ...[
          const _GroupHeader('昨天'),
          for (final t in view.yesterday) _tile(context, t),
        ],
        if (view.earlier.isNotEmpty) ...[
          const _GroupHeader('更早'),
          for (final t in view.earlier.take(_earlierPreviewCount))
            _tile(context, t),
          if (earlierRemainder.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 18),
                child: TextButton.icon(
                  icon: Icon(
                    earlierExpanded ? Icons.expand_less : Icons.expand_more,
                  ),
                  label: Text(
                    earlierExpanded
                        ? '收起'
                        : '展开其余 ${view.earlier.length - _earlierPreviewCount} 条',
                  ),
                  onPressed: () {
                    setState(() => _earlierExpanded = !earlierExpanded);
                    if (focusInRemainder) controller.clearFocus();
                  },
                ),
              ),
            ),
          if (earlierExpanded)
            for (final t in earlierRemainder) _tile(context, t),
        ],
        const _GroupHeader('废弃'),
        if (abandoned.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 4, 18, 12),
            child: Text('没有废弃的任务',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        for (final task in abandoned) _tile(context, task),
      ],
    ));
  }

  /// 这一页是回收站的入口（§6.14）：**已经滚到顶**还继续往下拉，就把行程喂给
  /// 控制器。与今日页进编排同一套判据——只认手指拖（`dragDetails != null`），
  /// 鼠标滚轮"滚到头继续滚"是常态，认了就是天天误触；选择模式下不接。
  Widget _withTrashPull(Widget child) {
    if (selection.selecting) return child;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis != Axis.vertical) return false;
        if (n is OverscrollNotification &&
            n.dragDetails != null &&
            n.overscroll < 0) {
          // 顶部继续下拉时 overscroll 是负的（像素已经不能再减）。
          controller.pullTrash(-n.overscroll);
        } else if (n is ScrollEndNotification) {
          controller
              .settleTrash(n.dragDetails?.velocity.pixelsPerSecond.dy ?? 0);
        }
        return false;
      },
      child: child,
    );
  }

  Widget _tile(BuildContext context, Task task) => TaskTile(
        controller: controller,
        task: task,
        dimmed: true,
        highlight: task.id == controller.focusedTaskId,
        selecting: selection.selecting && !task.isAbandoned,
        selected: selection.contains(task.id),
        onTap: selection.selecting
            ? (task.isAbandoned ? null : () => selection.toggle(task.id))
            : () => showTaskDetailSheet(context, task),
        onLongPress: selection.selecting
            ? null
            : () => showTaskMenu(context, controller, task,
                kind: task.isAbandoned
                    ? TaskMenuKind.abandoned
                    : TaskMenuKind.completed,
                onSelectMode:
                    task.isAbandoned ? null : () => selection.begin(task.id)),
      );
}

/// 组头：中性色小圆点 + 标签（存档不是状态，不借逾期/强调那些语义色）。
class _GroupHeader extends StatelessWidget {
  final String label;

  const _GroupHeader(this.label);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
