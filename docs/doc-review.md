# Pi 文档评审

## 启用

本地需要 Git、PowerShell 7 和已配置模型凭据的 Pi。在本仓库执行一次：

    git config --local core.hooksPath .githooks

Git 在提交或合并更新分支后检查文档改动，有改动时才调用 Pi。报告显示在提交输出中，提交者核实证据并修正成立的问题。评审意见和调用失败都保留本次提交。要停用本仓库的钩子，运行 git config --local --unset core.hooksPath。

## 评审范围

普通提交与第一父提交相比，自动合并与合并前的分支相比。Pi 收到 README.md、AGENTS.md 和 docs/ 下 Markdown 的差异、两份 AGENTS.md，以及和改动文档互相引用的部分正文。自动补充最多 6 份相关文档，每份最多 8,000 字符。外部研读资料目录 docs/references/ 不参与自动评审。Pi 关闭工具、会话保存和额外推理。

## 配置与重跑

脚本优先从 PATH 找 Pi，也会尝试 Windows npm 的默认安装目录。GTD_PI_COMMAND 可指定其他安装路径，默认模型是 deepseek/deepseek-v4-flash，GTD_PI_MODEL 可覆盖。Pi 超过 60 秒未完成时，脚本停止调用并提示重跑。遇到 401 时，先恢复 Pi 所用模型的认证，再重跑：

    pwsh -File tool/review_docs.ps1 -Commit HEAD

省略 -Commit 可审查当前工作区相对于 HEAD 的已跟踪文档改动。新文档可先加入暂存区。用 -Base 指定其他基线（与 -Commit 一起用可重跑一次合并），用 -Context 指明需要一起核对的仓库内文档、Dart 源码或测试，用 -Model 覆盖本次模型。
