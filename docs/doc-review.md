# Pi 文档评审

## 启用

本地需要 Git、PowerShell 7 和已配置模型凭据的 Pi。在本仓库执行一次：

    git config --local core.hooksPath .githooks

Git 在每次提交后运行评审，有文档改动时才调用 Pi。报告显示在提交输出中，提交者核实证据并修正成立的问题。评审意见和调用失败都保留本次提交。要停用本仓库的钩子，运行 git config --local --unset core.hooksPath。

## 评审范围

自动评审使用刚生成的提交及其第一父提交。Pi 收到根目录文档和 docs/ 下文档的 diff，以及同一提交中的两份 AGENTS.md。外部研读资料目录 docs/references/ 不参与自动评审。Pi 在关闭工具、会话保存和额外推理的模式下运行，资料会发送给本机 Pi 配置的模型。

## 配置与重跑

脚本优先从 PATH 找 Pi，也会尝试 Windows npm 的默认安装目录。GTD_PI_COMMAND 可指定其他安装路径，GTD_PI_MODEL 可选择已配置的模型。遇到 401 时，先恢复 Pi 所用模型的认证，再重跑：

    pwsh -File tool/review_docs.ps1 -Commit HEAD

省略 -Commit 可审查当前工作区相对于 HEAD 的已跟踪文档改动。新文档可先加入暂存区。用 -Base 指定其他基线，用 -Context 指明需要一起核对的仓库内文档、Dart 源码或测试，用 -Model 覆盖本次模型。
