# Pi 文档评审

## 启用

本地需要 Git、PATH 中的 Dart 和 PowerShell 7，以及已配置模型凭据的 Pi。在本仓库执行一次：

    git config --local core.hooksPath .githooks

钩子在提交或合并完成后运行。评审报告显示在 Git 命令输出中。报告和调用失败均不回滚提交或合并。要停用本仓库的钩子，运行 `git config --local --unset core.hooksPath`。

## 本地记录与提示词

检测到待评审的文档或代码差异后，每次运行都会在 `docs/pi-reviews/` 下单独保存一份 UTF-8 `.log` 文件。文件包含 UTC 时间、评审目标、已选定的模型，以及中文 Markdown 报告或失败摘要。脚本会输出保存路径。该目录由 Git 忽略，可以在本地查看和清理。没有待评审的差异时不会生成记录。

提交者核实 Pi 的建议后，在同一份报告的末尾追加 `## 提交者回复`，写上核实时间和有内容的处理结论。逐条说明修正、保留或待核对的理由。需要后续提交时，先写明处理方案，提交后补上提交号。没有发现时也记录结论。

有成功报告缺少回复时，`flutter test` 的评审回复检查和已启用的 Git 提交前、推送前钩子都会失败，并列出待回复的文件。可单独运行 `dart tool/check_review_replies.dart`。失败摘要和没有本地评审记录的检出可以通过检查。

评审提示词在 [tool/review_docs.ps1](../tool/review_docs.ps1) 中，搜索「评审这次 GTD 改动是否影响文档」可找到模板。脚本按差异收集证据，并连同 Git diff 交给 Pi。

## 评审范围

普通提交与第一父提交相比，Git 自动合并比较合并前后的分支内容。评审从文档和代码的 Git diff 定位变更。自动范围包括 根目录的 README.md 和 AGENTS.md、docs/ 下的 Markdown、lib/、test/、tool/、Git 钩子、安卓原生代码和 Windows runner。docs/references/ 不参与自动评审。

脚本读取仍存在的改动文档全文和两份 AGENTS.md，再按相互引用、显式文件路径和主题文件名挑选相关契约、实现或测试。只改代码时也对照相关文档，核实差异是否让文档中的行为、格式或默认值过时。提交评审从提交所指的 Git 快照读取证据，工作区评审读取已跟踪文件的当前内容。Pi 关闭工具、会话保存和额外推理。涉及行为的发现需要引用文档和实现或测试的证据，证据不足时列为待核对。

本地链接与锚点由 `test/docs_test.dart` 和 `dart run tool/check_docs.dart --strict` 检查。Pi 负责语义一致性和文档归属。

## 配置与重跑

用 Git 本地配置切换本仓库的模型，例如：

    git config --local gtd.piModel openai-codex/gpt-6-luna

用 pi --list-models 查看模型标识。模型优先级从高到低为 -Model、GTD_PI_MODEL、gtd.piModel、默认的 deepseek/deepseek-v4-flash。

脚本优先从 PATH 找 Pi，也会尝试 Windows npm 的默认安装目录。GTD_PI_COMMAND 可指定其他安装路径。Pi 超过 60 秒时停止调用，输出无效时提示重跑。遇到 401 时，先恢复 Pi 所用模型的认证，再重跑：

    pwsh -File tool/review_docs.ps1 -Commit HEAD

省略 -Commit 可审查当前工作区相对于 HEAD 的已跟踪文档改动。新文档可先加入暂存区。用 -Base 指定其他基线（与 -Commit 一起用可重跑一次合并），用 -Context 指明需要一起核对的仓库内文档、Dart 源码或测试，用 -Model 覆盖本次模型。
