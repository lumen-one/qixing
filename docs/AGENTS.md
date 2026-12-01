# 文档规则与索引

这份文件是**动手改文档之前**看的：先查这件事该落哪一份，再照规则写。
只想找内容的人跳过"写作与改动规则"那节，直接查上面两张表。

下面几份分工不同，别混：

- 仓库根的 `README.md`：这是什么、和普通待办的区别、怎么装（面向使用者）。
- 仓库根的 `AGENTS.md`：怎么跑、怎么打包、代码怎么分层、两个会踩的约定（面向改代码的人）。
- **本页**：文档放哪、怎么写、改哪一份。
- `architecture.md` / `ui-interaction.md`：正文。

一句话原则：**一份事实只有一个家**。定义只写在拥有它的那份里，别处一律改成链接。

## 什么时候动哪一份

| 位置 | 装什么 | 什么时候动它 |
|---|---|---|
| [`architecture.md`](architecture.md) | 分层、接口、领域模型与调度语义、插座清单、import 矩阵、架构守卫、已知局限 | 结构、内核语义或接口变更 |
| [`ui-interaction.md`](ui-interaction.md) | 入口、任务模型、创建流程、提醒系统、视觉、设置页、边界 | 交互需求变更 |
| [`panels/`](panels/README.md) | 面板四页 + App 四屏各自的规则（页面清单见该目录 README） | 改某个页面的行为 |
| [`formats/`](formats/README.md) | 持久化契约：`tasks.md` / `.gtd/` / `routines.md` / `主线.md` / `记录.md` | 改数据格式 |
| [`sockets/`](sockets/README.md) | 插座契约：每个插座的接口、适配器、引擎边界 | 加插座，或改某个插座的行为 |
| [`decisions/`](decisions/README.md) | 决策卡片：为什么这么做、当时否了什么、代价 | 做了一个半年后可能被重新质疑的取舍 |
| [`roadmap.md`](roadmap.md) | 未来方向：只差动手的、等触发条件的、已留插座未接的 | 想到新方向，或某个触发条件成立了 |
| [`references/`](references/README.md) | 外部项目的研读笔记与教学大纲，不是本项目口径（见该目录 README） | 基本不动 |

## 我要找 X

| 我想知道 | 去这里 |
|---|---|
| 改代码前先读什么 | `architecture.md` §0–§2 |
| 某个类型/字段什么意思 | `architecture.md` §3.1 词汇表 |
| 有哪些命令、各自的规则 | `architecture.md` §3.5 命令清单 |
| 加一个插座实现（存储 / 算法 / 通知 / 同步） | [`sockets/`](sockets/README.md) 总表 → 对应那页；接口草图在 `architecture.md` §4.1 |
| 两个引擎怎么分工、悬浮面板怎么装配 | [`sockets/delivery.md`](sockets/delivery.md) |
| 什么时候会响、为什么这一条被顺延 | [`sockets/reminder.md`](sockets/reminder.md) |
| 同步哪些文件、冲突了谁赢 | [`sockets/sync.md`](sockets/sync.md) |
| 某个面板怎么动 | `panels/` 下对应那一页 |
| 今日编排怎么动、时间轴存哪 | [panels/plan.md](panels/plan.md) / [formats/plan.md](formats/plan.md) |
| 页序、默认打开哪页、面板头显示什么 | `panels/README.md` |
| 数据文件长什么样、怎么配对、怎么迁移 | `formats/` |
| 为什么这么设计、当时否了什么 | `decisions/` |
| 以后可能做什么、什么条件下做 | `roadmap.md` |
| 有哪些已知局限（登记在案、不是待办） | `architecture.md` §11 |
| 有意不做什么 | `ui-interaction.md` §11 |
| 要加功能，先改哪 | 契约在 `architecture.md` §3.5，交互在 `ui-interaction.md` §4–§9（按功能分节） |
| 设置页有哪些项 | `ui-interaction.md` §9 |

## 写作与改动规则

1. **先改文档再改代码**。结构、接口、数据格式、交互的变更，先在对应文档里落定，
   再动实现——提交也按这个顺序拆笔，方便回滚。
2. **一份事实一个家**。修改契约或新增决策时，查找同一主题的旧定义、索引和决策卡，
   在同一次改动中收回重复定义、修正引用并更新替代关系。字段以格式契约和实际读写行为核对，
   其他文档只解释本层影响并链接契约。可用反例验证的漏报优先交给回归测试。
3. **只写现状**。正文不写"已实现 / 计划中 / 这次改成了"：状态由代码和测试承载，
   历史归 commit，理由归 `decisions/`。真有边界要登记，写进 `architecture.md` §11 或
   `ui-interaction.md` §11 的表格里。想写计划，去 `roadmap.md`。

   两种"历史"处理相反，别混：**被撤销的旧口径**就地划掉（`~~…~~`）并在旁边一句写清
   为什么撤——读者需要知道"这条路走过、不通"；**进度与完成账本**（版本 changelog、
   "已完成 ✅"清单）一律不留，它只是工作日志，commit 里有。

4. **引用怎么写**。`§3.1` 这类编号**不带文件名时只在本文档内用**。跨文件二选一：

   - **路径链接**（正文首选）——四个方向：`docs/` 根 → 子目录
     `[formats/sidecar.md](formats/sidecar.md)`；子目录 → 同目录 `[今日清单页](today.md)`；
     子目录 → 正文 `[展开后默认页面](../ui-interaction.md#default-panel-page)`；
     子目录 → 另一子目录 `[formats/mainline.md](../formats/mainline.md)`。
   - **全文件名 + §**（查表、一句里要指好几节时用）：`` `architecture.md` §3.1 ``。
     本文件上面两张表就是这种写法。

   引用设置清单中的单项时，用有名称的显式锚点，避免条目调整后指错。

   **不能只写 `§3.5`，也不能写别名**（`架构合同 §6`、`arch §5.1`）——两种都会被当成
   本文档的章节，指错了也查不出来（门禁对紧贴 `§` 的别名直接警告）。编号还会随文档
   拆分搬家，路径链接至少点得进去、错了看得出来。

5. **什么时候写决策卡片**：见 [`decisions/README.md`](decisions/README.md)。
   一句话判据——这个取舍半年后可能被重新提出来。

6. **文档坏了 `flutter test` 会红**。`test/docs_test.dart` 扫仓库根的 `README.md` /
   `AGENTS.md` 与 `docs/**/*.md`，查这些事：死链、自指链接
   （`[主线文件](mainline.md)` 写在 mainline.md 里，点进去还是这一页）、
   章节引用指不到东西（含 `§4.2 的边界表` 这种指向已搬空的索引节）、
   代码块里的链接（渲染成字面文本、点不了）、正文出现状态词
   （"这次改成 / 已实现 / 【规划】/ ✅"）、正文出现版本号
   （`v1.27` 这类——版本号本来是坐标，可它指向的 changelog 与决议表都不在文档里，
   读者拿着它无处可查；写进反引号当示例不算）、`§` 前面紧贴文档别名
   （`架构合同 §6` 会被当成本文档，指错也查不出来——写路径链接）、
   本地 Markdown 链接的锚点，以及子目录 README 的索引漏项（目录里每份 `.md` 都要在 README 里有实际链接）、
   以及行尾（`docs/**` 与根 md 一律 CRLF，混用即报错；`references/` 是 LF，豁免）。
   不用记命令——跑测试就顺带查了。

   想只看文档（比全量测试快）：`dart run tool/check_docs.dart`，加 `--strict`
   时警告也算失败。扫描缺少必需文档时，命令直接失败。

   改检查规则本身（`tool/doc_lint.dart`）时跑 `test/doc_lint_test.dart`——门禁
   自己也得被测，否则它只是"看起来在检查"。写新规则时先写反例（断言它会红），
   不然没法证明它不是永远绿。
