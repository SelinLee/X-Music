---
description: Git 分支与 Pull Request 提交规范（严禁未经批准直接操作 main 分支）
---

# Git 提交与分支保护规则

在操作本仓库的 Git 分支、提交与推送时，必须无条件遵守以下约束：

1. **所有提交必须走 Pull Request**：
   - 任何代码、配置或文档修改，都必须从最新的 `main` 切出独立的功能/修复分支（如 `feat/...`、`fix/...`、`docs/...`），推送到该分支并通过 `gh pr create` 创建（或更新已有）Pull Request。
2. **严禁擅自操作 `main` 分支**：
   - 未经用户在当前轮次**明确批准**，严禁向 `main` 分支直接执行 `git commit`、`git push`、`git push --force` / `--force-with-lease`，也严禁自行执行 `gh pr merge` 合并 PR 到 `main`。
   - 即使上一个 PR 刚刚合并、或改动非常微小（如单行修复、文档调整），后续新改动也必须重新开分支走 PR，不得顺手在 `main` 上直接提交。
3. **涉及 `main` 或历史改写前必须先征求确认**：
   - 凡是涉及合并 PR 到 `main`、发布 Release 标签、或改写远端分支历史的操作，必须先向用户说明影响并等待明确同意后再执行。
