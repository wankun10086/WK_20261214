# GitHub 自动上传原则

## 触发条件
- 当用户在对话中表达“这次上传”、“顺便上传”、“构建完上传”、“传到 GitHub”、“同步到 GitHub”等上传意图时，自动启用本次任务的 GitHub 上传流程。
- 若用户未在对话中提及上传意图，则**不要**自动推送到 GitHub。

## 执行时机
- 若本次任务包含构建（如 `maker_build_current_directory` 或其他项目构建流程），必须在**构建成功完成后立即上传到 GitHub**，无需再次向用户确认。
- 若本次任务无构建步骤但用户明确要求“这次上传”，则在修改并验证完成后立即上传。
- 若构建失败，先中止上传并报告错误，避免推送无法构建的代码。

## 上传规范
- **保留 `origin` 不动**：`origin` 绑定 TapTap Maker 远端，严禁修改/删除 `origin`、严禁修改 `branch.main.remote`（保持为 `origin`），不要向 `origin` 执行普通 `git push`。
- **目标远端与分支**：始终推送至 `github` remote 的 `main` 分支：
  - 仓库：`https://github.com/wankun10086/WK_20261214`
  - 命令：`git push github main`（不要加 `-u`）
- **暂存与安全检查**：执行 `git status`，仅提交项目源码、资源与受控配置（如 `scripts/`、`assets/`、`GEMINI.md`、`.gitignore` 等），确认不包含 `.maker-mcp/config.json`、临时文件、日志或任何密钥/Token。
- **提交信息**：根据本次改动自动生成简洁清晰的提交说明（如 `feat: ...` / `fix: ...` / `chore: ...`）。
- **结果回报**：上传完成后回报 commit hash、简短变更摘要与 GitHub 仓库链接。
