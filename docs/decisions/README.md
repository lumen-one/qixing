# 决策卡片

正文只写"现在是什么样"，不写"为什么是这样"。理由住在这里。

## 什么时候写一张

**半年后有人可能重新提同一个问题的取舍。** 具体是这四类：

- 算法或排序的取舍（为什么分这几档、为什么这个系数）；
- 数据形态的取舍（为什么两个文件而不是一个、为什么这个字段不落盘）；
- 交互上"反直觉但有意为之"的选择（为什么点按不是入口、为什么两个方向不对称）；
- 明确否掉过一条看起来更简单的路。

**不写**：机械改动、局部 UI 调整、纯 bug 修复、重命名、性能微调。这些 commit message 就够了。

## 卡片骨架

```markdown
# 决定：<一句话，现在时>

记录：YYYY-MM-DD
状态：生效中

## 问题

<当时卡在哪。不写方案也要能读懂——写给人看，不是写给自己回忆。>

## 决定

<现在是什么样。现在时。能被代码验证。>

## 备选与为什么输

<至少一条认真想过的路，以及它输在哪。这一面是整张卡片最值钱的部分：
  只记结论的卡片，等于邀请别人半年后再来争论一遍。>

## 代价

<这条决定花了什么、放弃了什么、哪一类场景变差了。写不出代价的，通常是还没想清。>
```

## 卡片怎么"死"

卡片不跟时间死，跟**它描述的那个机制**一起死：

- **机制被删了** → 删卡片。删之前确认没有别的卡片引用它。
- **机制被取代了** → 新卡片写清"取代了哪张"和"旧理由哪几条还成立"；旧卡片标
  `状态：已被 <新卡片> 取代`，内容留着不删（它是这段历史的唯一载体）。
- **机制还在跑** → 卡片必须还在，而且必须准确。机制改了而卡片没改，比没有卡片更糟。

新增或替换决策时，在同一次改动里查同主题的旧卡，并更新本索引的状态和指向。
索引只写主题与替代关系，具体行为由契约页和相应卡片说明。

## 现在有哪些

| 卡片 | 主题 |
|---|---|
| [2026-10-21-sort-four-tiers.md](2026-10-21-sort-four-tiers.md) | 排序四档：不可行任务单独一池 |
| [2026-10-22-today-plan.md](2026-10-22-today-plan.md) | 今日编排：独立文件、覆盖页、不并入任务 |
| [2026-10-23-plan-three-days.md](2026-10-23-plan-three-days.md) | 编排：三天窗口、改时刻即归位（昨天编辑入口见[今日编排](../panels/plan.md)） |
| [2026-10-24-android-markdown-pick.md](2026-10-24-android-markdown-pick.md) | 安卓挑灵感文件自己发 SAF：file_picker 只回缓存副本 |
| [2026-10-24-calendar-add-and-done-dot.md](2026-10-24-calendar-add-and-done-dot.md) | 日历：长按某天加任务，干完的活留蓝点 |
| [2026-10-24-create-date-first.md](2026-10-24-create-date-first.md) | 新建先问日期再填表单：日期不当默认值 |
| [2026-10-25-branch.md](2026-10-25-branch.md) | 支线与编排共用一块覆盖页，数据各是各的 |
| [2026-10-25-mainline-month-note.md](2026-10-25-mainline-month-note.md) | 月记单独一段：不把整月折成一条圈 |
| [2026-10-28-calendar-three-dots.md](2026-10-28-calendar-three-dots.md) | 日历的点分三色：按类型配、按明度分三层 |
| [2026-10-28-create-month-calendar.md](2026-10-28-create-month-calendar.md) | 新建先选日期（选日期后的时刻流程已由 [11 月 28 日决策](2026-11-28-create-time-before-form.md) 取代） |
| [2026-10-28-mode-as-information-depth.md](2026-10-28-mode-as-information-depth.md) | 两档调度模式 = 信息深度的阶梯，界面按档裁剪、数据不留空白 |
| [2026-10-28-tile-time-and-detail-slim.md](2026-10-28-tile-time-and-detail-slim.md) | 清单行右端只报时间，详情卡只留看 |
| [2026-10-29-plan-reminder.md](2026-10-29-plan-reminder.md) | 编排条目到点发静音消息，不变成任务 |
| [2026-10-31-plan-drag-aligns-time.md](2026-10-31-plan-drag-aligns-time.md) | 编排拖动 = 把时刻对齐到旁边那条 |
| [2026-10-31-pool-plan-date-order.md](2026-10-31-pool-plan-date-order.md) | 任务池计划段按日期排，取消手动整理序 |
| [2026-10-31-suspend-daily-habit.md](2026-10-31-suspend-daily-habit.md) | 挂起 = 长期散件的每日「今天做过」，次日自动回挂 |
| [2026-11-01-dialog-presentation.md](2026-11-01-dialog-presentation.md) | 新建流程从底部升起，详情卡与日历居中 |
| [2026-11-04-plan-repeat.md](2026-11-04-plan-repeat.md) | 每日循环：每天复制一份模板到当天，改动不回流 |
| [2026-11-06-mainline-log-no-overlap.md](2026-11-06-mainline-log-no-overlap.md) | 主线记录：段不重叠、文字常驻列表，日历只画色带 |
| [2026-11-07-mainline-abandon.md](2026-11-07-mainline-abandon.md) | 主线：完成之外还有废弃归档，两类并排 |
| [2026-11-07-mainline-record-decoupled.md](2026-11-07-mainline-record-decoupled.md) | 主线记录页只记人写的那一半，色带压在数字后面 |
| [2026-11-08-record-book-independent.md](2026-11-08-record-book-independent.md) | 记录与主线分家：各住一个文件，记录页没有只读态 |
| [2026-11-09-log-date-repick.md](2026-11-09-log-date-repick.md) | 改记录日期回日历重圈一次，保存撞车不关框 |
| [2026-11-12-task-alarm-switch.md](2026-11-12-task-alarm-switch.md) | 闹钟是每件任务自己的开关，普通提醒一律有声 |
| [2026-11-26-daily-digest-reminder.md](2026-11-26-daily-digest-reminder.md) | 每日收尾提醒：走站点表、只排下一次、件数只算今日页编号条目 |
| [2026-11-28-create-time-before-form.md](2026-11-28-create-time-before-form.md) | 新建点某天先问时刻：确定才进表单，取消退回月历 |
| [2026-11-28-daily-note.md](2026-11-28-daily-note.md) | 日签单独一段，入口跟设定时刻走 |
| [2026-11-28-note-flow.md](2026-11-28-note-flow.md) | App 首页按"月节 + 段卡 + 日行"读记录：段按结束日、今天置顶、空白日跳过 |
| [2026-11-29-material-design-1.md](2026-11-29-material-design-1.md) | 视觉语言取 2014 年那版 Material Design：三元组配色、固定排版阶梯（已被回退取代） |
| [2026-11-29-paper-head-round-corners.md](2026-11-29-paper-head-round-corners.md) | 面板头回纸色，圆角与 FAB 回到改造前的档位（已被回退取代） |
| [2026-11-30-revert-md1.md](2026-11-30-revert-md1.md) | 视觉退回 MD1 之前：方角太锐利、阴影与卡片的噪音压过内容 |
| [2026-11-30-app-home-month-card.md](2026-11-30-app-home-month-card.md) | App 首页 = 本月卡 + 目标 + 一条时间轴：月目标就是月记，回顾只剩一个入口 |
| [2026-11-30-activity-card-depth.md](2026-11-30-activity-card-depth.md) | 近期活动按"有没有写下来的字"分深浅，段卡吸收段内完成件 |

待补（都是"会被重新质疑"的取舍，按需要慢慢写）：

- 锚点跨重锚沿用（为什么命令不能重算锚点，否则会把别人的提醒往后推）
- 提醒间隔两段式（为什么裕度大了要转对数，而不是硬顶）
- snooze 到期的定时触点（为什么要在 `pollReminder` 开头 refresh）
