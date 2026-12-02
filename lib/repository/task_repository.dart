import '../domain/task.dart';
import '../domain/trash.dart';

/// 文件变更事件类型。【待细化】后续按需细分 created/updated/deleted。
enum RepoChangeType { changed }

class RepositoryEvent {
  final RepoChangeType type;
  final String path;
  final DateTime at;

  const RepositoryEvent(this.type, this.path, this.at);
}

/// 任务仓储抽象。UI 和 Scheduler 永远不直接读写 Markdown，
/// 它们只认识这个接口。Markdown 只是第一种实现。
abstract class TaskRepository {
  Future<List<Task>> loadAll();

  Future<Task?> getTask(String id);

  /// 仅更新属性时，可保留已有的人类文档原行。
  Future<void> save(Task task, {bool preserveHumanLine = false});

  Future<void> delete(String id);

  // ---- 软删除三件套（D11：删除 = 移入内核属性目录的 .trash/，可捞回）----

  /// 移入回收站。双文档形态下 = 内核属性文件移入 `.gtd/.trash/` +
  /// 移除人类文档原行（内容保存在回收站文件）。
  Future<void> moveToTrash(String id);

  /// 回收站里的任务，**按删除时刻倒序**（最近删的在最前）。
  Future<List<TrashEntry>> loadTrash();

  /// 周期规则用此查询避免重新生成用户主动废弃后删除的实例。
  Future<bool> isAbandonedInTrash(String id);

  /// 从回收站恢复到废弃分类。
  Future<void> restore(String id);

  /// 彻底删除回收站里的某一条（单条真删，回收站页显式触发）。
  Future<void> purgeFromTrash(String id);

  /// 清空回收站（真删，回收站页显式触发）。
  Future<void> purgeTrash();

  /// 整理内核属性目录：删掉与人类文档里任何一行都对不上的副本，返回删掉的个数。
  /// 与 [purgeTrash] 是两件事——回收站里的是"人删掉的任务"，这里是"没人认领的孤儿"。
  Future<int> pruneOrphans();

  /// 可选能力：文件监听。null = 平台/实现不支持（如安卓 SAF），
  /// 调用方降级为"回到前台时刷新"。
  Stream<RepositoryEvent>? watch();

  /// 解析与合并告警（流向见 docs/architecture.md 附录 B）。
  List<String> get warnings;
}
