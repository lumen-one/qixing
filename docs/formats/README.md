# 数据格式（附录 B）

> 持久化契约的正典都在这个目录；`architecture.md` 的附录 B 只指向这里。
> 改格式（字段、行语法、配对规则、迁移路径）先改这里，再改代码。

| 主题 | 文件 |
|---|---|
| B.0 目录布局、为什么是双文档 | 本页 |
| B.1 人类文档 `tasks.md` | [tasks-md.md](tasks-md.md) |
| B.2 内核属性文档 `.gtd/<任务id>.md` | [sidecar.md](sidecar.md) |
| B.3 两条文档怎么对上号 · B.4 软删除 | [matching.md](matching.md) |
| B.5 旧格式兼容与 `routines.md` | [routines.md](routines.md) |
| B.6 `主线.md`（主线 / 行为链） | [mainline.md](mainline.md) |
| B.7 `编排.md` 与 `每日记录.md`（按日时间轴） | [plan.md](plan.md) |
| B.8 `支线.md`（任务分组，条目是任务引用） | [branch.md](branch.md) |
| B.9 `速记.md`（标签页便签） | [speednote.md](speednote.md) |
| B.10 `记录.md`（日历上的记录段与月记） | [logbook.md](logbook.md) |
| B.11 每日未完成快照 | 本页 |


## B.0 目录布局

```text
tasks/                       ← 任务目录（设置里可选，GTD_TASKS_DIR 可覆盖）
├── tasks.md                 ← 【人类文档】所有任务：一个文档，# 标题分类，一行一条
├── .gtd/                    ← 【内核属性文档】应用自己写，一个任务一个
│   ├── <任务id>.md          　任务id / 工作强度 / 优先级 / 时间裕度 / 剩余工作量
│   │                       　（**长期任务只有 id + title 两行**）
│   ├── log.md               　操作流水（append-only；**不是任务文档**，
│   │                        　内核属性扫描与文件监听都跳过它）
│   ├── day-history/           每日未完成快照（B.11）
│   └── .trash/              　软删除的内核属性文件（Obsidian 可见可捞）
├── routines.md              ← 周期规则（B.5）
├── 主线.md                  ← 主线 / 行为链（B.6；应用维护整份）
├── 记录.md                  ← 日历上的记录段与月记（B.10；应用维护整份）
├── 编排.md                  ← 计划时间轴（B.7）
├── 每日记录.md              ← 实际记录时间轴（B.7）
├── 支线.md                  ← 任务分组，条目是任务引用（B.8；应用维护整份）
├── 速记.md                  ← 标签页便签，一条速记一个 frontmatter 块（B.9；应用维护整份）
├── settings.json            ← 应用设置
└── legacy-tasks/            ← 旧"一任务一文件"的迁移存档（只进不出）
```

**为什么是双文档**：人的东西和机器算的东西混在一个文件里，任何一方改动都可能糟蹋
另一方（用户手写的内容被机读字段淹掉、应用的字段被手改搞坏）。分成两个文档之后，
"谁写谁负责" 落到文件层面：**人写 `tasks.md`，内核写 `.gtd/`，应用只改自己那半边。**

<a id="day-history"></a>

## B.11 每日未完成快照

`.gtd/day-history/YYYY-MM-DD.json` 以本地日历日期命名，每个文件是按当日清单顺序保存的
UTF-8 JSON 数组。每行任务保存 `id`、`title` 和 `deadline`，时刻用 ISO 8601 字符串或 `null`。
空数组表示观察到当天没有剩余任务。缺少文件时采用[当天详情](../panels/app-home.md#当天详情)的旧日期口径。

App 主引擎只更新当前日期，在启动、任务重锚后和定时检查时保存有变化的清单；跨日保留上一份。
快照来自设备当时的调度结果，保存在本机。

