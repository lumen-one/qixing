part of '../task_service.dart';

/// 回收站子域（D11）：软删除 / 恢复 / 清空 / 回收清单。
///
/// 以 extension 形式挂在 [TaskService] 上（part of 同一库），调用方所见 API
/// 与拆分前完全一致；static 成员仍在主文件的类体内。
extension TaskServiceTrash on TaskService {
  /// 废弃保留任务和完成记录，供撤销或稍后恢复。
  Future<void> abandonTasks(
    List<String> ids, {
    EventOrigin origin = EventOrigin.user,
  }) async {
    final at = now().toIso8601String();
    final updated = [
      for (final id in ids.toSet())
        if (byId(id) case final task?)
          TaskService._withMeta(task, (m) => {...m, Task.abandonedAtKey: at}),
    ];
    await _persistBatch(
      updated,
      DomainEventType.taskAbandoned,
      origin,
      preserveHumanLine: true,
    );
  }

  /// 显式恢复回到未完成清单，撤销则保留废弃前的完成状态。
  Future<void> restoreAbandonedTasks(
    List<String> ids, {
    bool undo = false,
    EventOrigin origin = EventOrigin.user,
  }) async {
    final updated = [
      for (final id in ids.toSet())
        if (byId(id, includeAbandoned: true) case final task?
            when task.isAbandoned)
          _restoreAbandoned(task, undo: undo),
    ];
    await _persistBatch(
      updated,
      DomainEventType.abandonedTaskRestored,
      origin,
      preserveHumanLine: undo,
    );
  }

  Task _restoreAbandoned(Task task, {required bool undo}) {
    final restored = TaskService._withMeta(
      task,
      (m) => m..remove(Task.abandonedAtKey),
    );
    if (undo) return restored;
    if (task.type == TaskType.routine) {
      // 历史实例也需要在普通任务清单里有落点。
      final converted = TaskService._withMeta(restored, (m) {
        m
          ..remove('type')
          ..remove('routine')
          ..remove('routine_date')
          ..remove('routine_remind')
          ..remove('routine_skipped');
        if (task.deadline != null) m['type'] = 'fixed';
        return m;
      });
      return TaskService._asUncompleted(
        converted,
      ).copyWith(clearWork: task.deadline == null);
    }
    if (restored.status == TaskStatus.snoozed &&
        !(restored.snoozedUntil?.isAfter(now()) ?? false)) {
      return restored.copyWith(status: TaskStatus.active, clearSnooze: true);
    }
    return restored.isCompleted
        ? TaskService._asUncompleted(restored)
        : restored;
  }

  /// 软删除：内核属性文件移入 `.gtd/.trash/`，人类文档里移除原行。
  Future<void> deleteTask(
    String id, {
    EventOrigin origin = EventOrigin.user,
  }) async {
    if (byId(id, includeAbandoned: true) == null) return;
    await repo.moveToTrash(id);
    _tasks = _tasks.where((t) => t.id != id).toList();
    _emit(DomainEventType.taskDeleted, id, origin);
    await recomputeSchedule(origin: origin);
  }

  /// 批量软删除（选择模式，ui 文档 §10#23）：回收站的文件搬移本来就是逐条 IO，
  /// 但**事件与重算只做一次**——逐条调 [deleteTask] 会让清单一条条闪。
  Future<void> deleteTasks(List<String> ids,
      {EventOrigin origin = EventOrigin.user}) async {
    final targets = [
      for (final id in ids)
        if (byId(id, includeAbandoned: true) != null) id,
    ];
    if (targets.isEmpty) return;
    for (final id in targets) {
      await repo.moveToTrash(id);
    }
    final gone = targets.toSet();
    _tasks = _tasks.where((t) => !gone.contains(t.id)).toList();
    _emit(DomainEventType.taskDeleted, targets.first, origin);
    await recomputeSchedule(origin: origin);
  }

  /// 批量从回收站恢复到废弃分类，统一回读一次再发一个事件。
  Future<void> restoreTasks(
    List<String> ids, {
    EventOrigin origin = EventOrigin.user,
  }) async {
    if (ids.isEmpty) return;
    for (final id in ids) {
      await repo.restore(id);
    }
    // 回收站里的任务不在内存 `_tasks` 中，必须回读（同 [restoreTask]）。
    await refreshSchedule(origin: origin);
    _emit(DomainEventType.taskRestored, ids.first, origin);
  }

  /// 从回收站恢复到废弃分类。
  Future<void> restoreTask(
    String id, {
    EventOrigin origin = EventOrigin.user,
  }) async {
    await repo.restore(id);
    // 这里必须读盘：回收站里的任务不在内存 `_tasks` 中（v1.16 起命令默认
    // 不再回读，只有这种"盘上有、内存里没有"的情况才需要）。
    await refreshSchedule(origin: origin);
    _emit(DomainEventType.taskRestored, id, origin);
  }

  /// 清空回收站（真删，回收站页显式触发）。
  Future<void> purgeTrash({EventOrigin origin = EventOrigin.user}) async {
    await repo.purgeTrash();
    _emit(DomainEventType.trashPurged, '', origin);
  }

  /// 彻底删除回收站里的某一条（真删，回收站页的行尾菜单触发）。
  ///
  /// 与 [purgeTrash] 同一个事件：订阅者要的都是"回收清单变了，重读一遍"，
  /// taskId 报被删的那一条。
  Future<void> purgeTask(String id, {EventOrigin origin = EventOrigin.user}) async {
    await repo.purgeFromTrash(id);
    _emit(DomainEventType.trashPurged, id, origin);
  }

  /// 整理内核属性目录：删掉没人认领的副本（设置页显式触发）。
  /// 与清空回收站不是一回事——回收站里是"人删掉的任务"，这里是"没人认领的副本"。
  /// 删完要重读盘：配对结果取决于目录里还剩哪些文件。
  Future<int> pruneKernelFiles({EventOrigin origin = EventOrigin.user}) async {
    final removed = await repo.pruneOrphans();
    if (removed > 0) await refreshSchedule(origin: origin);
    return removed;
  }

  /// 回收站清单（查询，不经缓存）。按删除时刻倒序，见 [TaskRepository.loadTrash]。
  Future<List<TrashEntry>> loadTrash() => repo.loadTrash();
}
