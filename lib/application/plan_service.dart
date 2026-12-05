import 'dart:async';

import '../domain/plan.dart';
import '../repository/plan_repository.dart';

/// 按日时间轴的应用服务（panels/plan.md §6.11）。
///
/// **与 TaskService 完全独立**：编排条目不是任务，这里不重锚调度、不发领域事件、
/// 不碰 `.gtd/`。编排与每日记录分别装配实例，编排实例还给站点表提供未来的条目
/// （[allReminders]）。
///
/// 每日循环（[repeatTemplate]）是同一份文件里的 `### 循环` 段：模板不生成副本，由
/// [ensureRepeatFor] 在某一天还没有段时整份复制过去。改动只留在当天，模板只在
/// [setRepeatFrom] / [clearRepeat] 两个命令里变（决定卡 2026-11-04-plan-repeat）。
///
/// 每个命令都是"**先读盘 → 改那一天 → 整份写回**"：两个引擎（应用内 / 悬浮窗）
/// 可能同时写同一个文件，读一遍再改能把"另一个引擎刚写的别的日子"带上，不至于被
/// 本地旧内存态抹掉（与主线同一套理由）。
class PlanService {
  final PlanRepository repo;
  final bool keepEmptyDays;

  PlanDocument _doc = PlanDocument();
  Future<void> _pending = Future.value();

  /// 编排变了（读盘 / 任何命令之后）。站点表协调者据此重挂整表——它不认识编排，
  /// 只认这个信号（决定卡 2026-10-29-plan-reminder）。
  final _changes = StreamController<void>.broadcast();

  PlanService({required this.repo, this.keepEmptyDays = false});

  /// 变更信号（广播；没有监听者时也不会攒）。
  Stream<void> get changes => _changes.stream;

  /// 解析告警（诊断用）。
  List<String> get warnings => repo.warnings;

  /// 全部日子（新→旧）。
  List<DayPlan> get days => _doc.days;

  /// 每日循环的模板；空 = 没开循环。
  List<PlanEntry> get repeatTemplate => _doc.template;

  /// 读盘（启动 / 文件变更 / 回前台时调；幂等）。
  Future<void> load() => _enqueue(() async {
        _doc = _sorted(await repo.load());
        _notifyChanged();
      });

  /// 某一天的条目；没有编排 → 空表。
  List<PlanEntry> entriesFor(DateTime day) {
    final key = planDayKey(day);
    for (final d in _doc.days) {
      if (planDayKey(d.day) == key) return d.entries;
    }
    return const [];
  }

  /// 这一天是否已经有段，包括空白记录和被删空的循环段。
  ///
  /// 它和 [entriesFor] 的区别正是"空段"：删光条目的那一天看着没有内容，但已经生成过，
  /// 不该再补一份回来。
  bool hasDay(DateTime day) {
    final key = planDayKey(day);
    return _doc.days.any((d) => planDayKey(d.day) == key);
  }

  /// 下一条到点的条目：**严格晚于 [now]** 的最早一条；没有 → null。
  ///
  /// 判据全在 [allReminders] 里，这里只取表头，避免两套口径漂移。
  PlanReminder? nextReminder(DateTime now) {
    final all = allReminders(now);
    return all.isEmpty ? null : all.first;
  }

  /// 站点表用：未来所有编排站一次排全（升序）。
  ///
  /// **只排未来**是这一源的全部幂等机制：响过的条目自然落在过去，重排时再也挑不到它，
  /// 所以 `编排.md` 不需要"已响"标记（代价：错过不补响，登记在 arch §11）。
  /// 同一分钟的多条共用一个 [PlanReminder.id]，只留文件里的第一条。
  List<PlanReminder> allReminders(DateTime now) {
    final byId = <String, PlanReminder>{};
    for (final d in _doc.days) {
      final day = planDay(d.day);
      for (final e in d.entries) {
        final m = e.minutesOfDay;
        if (m == null) continue;
        final at = DateTime(day.year, day.month, day.day, m ~/ 60, m % 60);
        if (!at.isAfter(now)) continue;
        final id = planReminderId(day, m);
        byId.putIfAbsent(
            id, () => PlanReminder(id: id, at: at, title: e.title));
      }
    }
    final out = byId.values.toList()..sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// 追加一条：按时刻归位（同刻的排在已有那几条之后）。
  Future<void> addEntry(DateTime day, PlanEntry entry) =>
      _mutate(day, (entries) => sortPlanEntries([...entries, entry]));

  /// 改一条（标题 / 时刻）。**只有时刻变了才重排**：只改标题不该打散拖出来的顺序。
  Future<void> updateEntry(DateTime day, int index, PlanEntry next) =>
      _mutate(day, (entries) {
        if (index < 0 || index >= entries.length) return entries;
        final out = [...entries]..[index] = next;
        return entries[index].minutesOfDay == next.minutesOfDay
            ? out
            : sortPlanEntries(out);
      });

  /// 删一条。
  Future<void> removeEntry(DateTime day, int index) =>
      _mutate(day, (entries) {
        if (index < 0 || index >= entries.length) return entries;
        return [...entries]..removeAt(index);
      });

  /// 整日重写，保留传入的行序。
  Future<void> setEntries(DateTime day, List<PlanEntry> entries) =>
      _mutate(day, (_) => entries);

  /// 首次保存某天的记录。以磁盘中的日期段为准，保留已有记录。
  Future<void> initializeDay(DateTime day, List<PlanEntry> entries) =>
      _enqueue(() async {
        final disk = await repo.load();
        if (repo.warnings.isNotEmpty) {
          throw StateError('读取时间轴时遇到问题');
        }
        if (_hasDayIn(disk, planDayKey(day))) {
          _doc = _sorted(disk);
          _notifyChanged();
          return;
        }

        final next = _sorted(disk.copyWith(days: [
          ...disk.days,
          DayPlan(day: planDay(day), entries: _normalize(entries)),
        ]));
        await repo.save(next);
        _doc = next;
        _notifyChanged();
      });

  // ---- 每日循环 ----

  /// 这天还没有段、而循环开着 → 把模板整份复制过去。返回是否真的落了。
  ///
  /// **幂等**，启动 / 跨日 tick / 打开编排页都可以随便调：内存里已经有这一天（哪怕
  /// 是被删空的循环段）就直接返回，不读盘。
  Future<bool> ensureRepeatFor(DateTime rawDay) => _enqueue(() async {
        final day = planDay(rawDay);
        final key = planDayKey(day);
        if (_doc.template.isEmpty) return false;
        if (hasDay(day)) return false;
        // 内存说"没有"，可能只是另一个引擎刚写过：读一遍再判断。
        final disk = await repo.load();
        if (disk.template.isEmpty || _hasDayIn(disk, key)) {
          _doc = _sorted(disk);
          return false;
        }
        final next = _sorted(
          PlanDocument(
            days: [
              ...disk.days,
              DayPlan(day: day, entries: disk.template, repeated: true),
            ],
            template: disk.template,
          ),
        );
        await repo.save(next);
        _doc = next;
        _notifyChanged();
        return true;
      });

  /// 给"今天 + 明天"各补一次（见 [ensureRepeatFor]），返回生成的天数。
  ///
  /// 循环只补今天和明天。昨天以及更早的日期保留原有内容。
  Future<int> ensureRepeatAround(DateTime today) async {
    final day = planDay(today);
    var created = 0;
    if (await ensureRepeatFor(day)) created++;
    if (await ensureRepeatFor(DateTime(day.year, day.month, day.day + 1))) {
      created++;
    }
    return created;
  }

  /// 把 [day] 这一天的编排整份设为模板（开启 / 更新循环）。那天没有条目 → false。
  ///
  /// 同时给那天打上循环记号：它本身就是"照着模板落下来的"，删空之后也不该再补。
  Future<bool> setRepeatFrom(DateTime rawDay) => _enqueue(() async {
        final day = planDay(rawDay);
        final key = planDayKey(day);
        final disk = await repo.load();
        List<PlanEntry>? source;
        for (final d in disk.days) {
          if (planDayKey(d.day) == key) {
            source = d.entries;
            break;
          }
        }
        final entries = _normalize(source ?? const []);
        if (entries.isEmpty) return false;

        final next = _sorted(
          PlanDocument(
            days: [
              for (final d in disk.days)
                planDayKey(d.day) == key
                    ? DayPlan(day: d.day, entries: d.entries, repeated: true)
                    : d,
            ],
            template: entries,
          ),
        );
        await repo.save(next);
        _doc = next;
        _notifyChanged();
        return true;
      });

  /// 关掉循环：删掉模板段，并抹掉所有日子的循环记号。
  ///
  /// **一条编排都不删**：已经生成的那几天原样留着，只是变回普通的一天。空的循环段
  /// （用户当天删光留下的）顺手丢掉——它存在的唯一理由就是挡下一次生成。
  Future<void> clearRepeat() => _enqueue(() async {
        final disk = await repo.load();
        if (!disk.hasRepeat && !disk.days.any((d) => d.repeated)) return;
        final next = _sorted(
          PlanDocument(
            days: [
              for (final d in disk.days)
                if (!d.repeated)
                  d
                else if (d.entries.isNotEmpty)
                  DayPlan(day: d.day, entries: d.entries),
            ],
          ),
        );
        await repo.save(next);
        _doc = next;
        _notifyChanged();
      });

  /// 读盘 → 换掉那一天 → 整份写回。循环生成的编排和已有记录清空后保留日期段。
  Future<void> _mutate(
    DateTime day,
    List<PlanEntry> Function(List<PlanEntry>) change,
  ) =>
      _enqueue(() async {
        final disk = await repo.load();
        final key = planDayKey(day);
        final next = <DayPlan>[];
        var found = false;

        for (final d in disk.days) {
          if (planDayKey(d.day) != key) {
            next.add(d);
            continue;
          }
          found = true;
          final entries = _normalize(change(d.entries));
          if (entries.isNotEmpty || d.repeated || keepEmptyDays) {
            next.add(
                DayPlan(day: d.day, entries: entries, repeated: d.repeated));
          }
        }

        if (!found) {
          final entries = _normalize(change(const []));
          if (entries.isNotEmpty) {
            next.add(DayPlan(day: planDay(day), entries: entries));
          }
        }

        final doc = _sorted(PlanDocument(days: next, template: disk.template));
        await repo.save(doc);
        _doc = doc;
        _notifyChanged();
      });

  // 串行执行同一实例的读写，避免快速切换日期时，两次整份写回互相覆盖。
  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static bool _hasDayIn(PlanDocument doc, String key) =>
      doc.days.any((d) => planDayKey(d.day) == key);

  void _notifyChanged() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// 空标题的条目直接丢掉（输入框里按了回车又没写字的场景）。
  ///
  /// 已经规整的条目**原样拿回去**，不重新造成新对象：`PlanEntry` 没有值相等，
  /// 列表按对象身份做行 key——每次落盘都换一批新对象的话，拖动松手那一刻整列
  /// 行都会被当成新行重建（落下动画白做，看着像闪）。
  static List<PlanEntry> _normalize(List<PlanEntry> entries) => [
        for (final e in entries)
          if (e.title.trim().isNotEmpty)
            e.title == e.title.trim()
                ? e
                : PlanEntry(title: e.title.trim(), minutesOfDay: e.minutesOfDay),
      ];

  static PlanDocument _sorted(PlanDocument doc) => doc.copyWith(
        days: [...doc.days]..sort((a, b) => b.day.compareTo(a.day)),
      );
}
