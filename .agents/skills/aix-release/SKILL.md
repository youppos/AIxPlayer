---
name: aix-release
description: >-
  Publish a new Android release for the AIxPlayer (aix_player) project: run local
  verification, bump version, commit and push to remote main, tag vX.Y.Z to trigger
  GitHub Actions Android APK build, monitor CI every 5 minutes (fixing and retrying
  on failure), and update the GitHub Release notes while preserving APK info and
  SHA-256. Use when the user asks to push AIxPlayer, build/release an Android
  version, publish a tag, or attach release notes.
---

# AIxPlayer 安卓发版与发布说明流程

本技能规范 **AIxPlayer**（`dev.aixplayer.app`，仓库 `https://github.com/youppos/AIxPlayer.git`）从本地校验、提交推送、触发云端 Android Release 编译到写入中文发布说明的完整闭环。

## 0. 红线约束（必须遵守）

- **Shell 语法**：Windows PowerShell 5.1 下严禁使用 `&&` / `||`，改用 `;` 并检查 `$LASTEXITCODE`。
- **隔离编译环境**：执行 `dart` / `flutter` / `adb` 前先加载 `. .\scripts\android_env.ps1`。
- **严禁**修改全局 Git 配置（`git config --global`）。
- **严禁**使用 `git add -A` / `git add .`，务必显式列出待提交文件；严禁提交：
  - 自动生成文件：`macos/Flutter/GeneratedPluginRegistrant.swift`、`windows/flutter/*`
  - 私有/发码/签名文件：`.keys/`、`.env.local`、`android/key.properties`、`*.jks`、`*.keystore`、`tool/generate_license_interactive.ps1`
- **发布说明红线**：不写价格、不写作者邮箱；如需联系方式只保留官方 QQ 群 `1080525648`。
- **异常停机条件**（停下向用户汇报，不要强推或擅自绕过）：
  - `git push` 被拒绝（non-fast-forward / 远端有新提交）
  - 远端已存在 `vX.Y.Z` tag 且指向其他提交
  - CI 失败原因属于签名 / GitHub Secrets / workflow 基础设施问题
  - 同一 CI 报错修复 3 次仍失败

---

## 1. 检查当前状态与版本号

```powershell
Select-String -Path pubspec.yaml -Pattern "^version:"
git tag --sort=-creatordate | Select-Object -First 5
git status -s
git log -n 5 --oneline
gh --version
```

确认：
- 待发版本号 `X.Y.Z+BUILD`（通常基于上一个版本递增 patch 或按用户指定版本）。
- 上一版本 tag 到当前 `HEAD` 之间的变更内容（用于步骤 7 编写发布说明）：
  ```powershell
  git log <prev_tag>..HEAD --oneline
  ```

---

## 2. 全量本地验证

CI 会跑全量静态分析与单并发测试，推送前先在本地通过：

```powershell
. .\scripts\android_env.ps1
dart analyze
if ($LASTEXITCODE -eq 0) { flutter test --no-pub --concurrency=1 }
```

- 期望输出：`No issues found!` 且 `All tests passed!`。
- Windows 下务必保留 `--concurrency=1`，避免 Dart VM OOM。
- 若遇到 `paging file is too small` 类瞬时内存报错，可重试一次。

---

## 3. 升版本号与同步文档

1. 更新 `pubspec.yaml` 中的 `version: X.Y.Z+BUILD`。
2. 同步更新 `AGENTS.md` 第 1 节中的 `当前版本 \`X.Y.Z+BUILD\``。
3. 如本次包含重要架构或默认行为变更，顺手在 `AGENTS.md` 对应小节补一句简短说明。

---

## 4. 明确列出文件并本地提交

先提交尚未提交的功能/修复改动（如已在前序步骤提交过则跳过），再单独提交版本升级：

```powershell
# 示例：仅 stage 本次改动文件
git add <file1> <file2> ...
if ($LASTEXITCODE -eq 0) { git commit -m "feat(<scope>): <summary>" }

# 独立发版提交
git add pubspec.yaml AGENTS.md
if ($LASTEXITCODE -eq 0) { git commit -m "chore(release): bump version to X.Y.Z+BUILD" }

git status -s
git log -n 3 --oneline
```

提交后确认 `git status -s` 中无意外漏提交或误提交文件。

---

## 5. 推送远端并打 `vX.Y.Z` Tag 触发编译

推送前先确认远端不存在同名 tag：

```powershell
$remoteTag = git ls-remote --tags origin refs/tags/vX.Y.Z
if ($remoteTag) { Write-Output "REMOTE_TAG_EXISTS:$remoteTag"; exit 2 }
git push origin main
if ($LASTEXITCODE -eq 0) { git tag vX.Y.Z; git push origin vX.Y.Z }
if ($LASTEXITCODE -eq 0) {
  Start-Sleep -Seconds 3
  gh run list --workflow build-apk.yml --limit 3 --json databaseId,headBranch,status,conclusion,createdAt,url
}
```

`.github/workflows/build-apk.yml` 会监听 `v*` 标签推送，依次执行：
`flutter pub get` → AGP 9 插件 ProGuard 兼容修补 → `build_runner` → `flutter analyze` → `flutter test --no-pub --concurrency=1` → `flutter build apk --release --split-per-abi --no-pub` → 发布 `AIxPlayer-vX.Y.Z-arm64-v8a.apk` 到 GitHub Releases。

---

## 6. 每 5 分钟巡检 CI 编译状态

若用户要求等待/监控编译结果，使用 `schedule` 工具设置非 daemon 定时任务：

- `CronExpression`: `"*/5 * * * *"`
- `Prompt`: `检查 AIxPlayer vX.Y.Z GitHub Actions 编译：gh run list --workflow build-apk.yml --limit 3；失败则用 gh run view <id> --log-failed 定位修复并重推 tag；成功则写入 Release 功能说明并取消本定时任务。`

每次触发执行：

```powershell
gh run list --workflow build-apk.yml --limit 3 --json databaseId,headBranch,status,conclusion,createdAt,url
```

- **`queued` / `in_progress`**：继续等待下一轮检查。
- **`failure`**：
  1. 拉取失败日志：`gh run view <databaseId> --log-failed`。
  2. 仅针对报错本身在本地修复，不要做无关重构。
  3. 重新通过步骤 2 的本地验证。
  4. 提交 `fix(ci): <原因与修复>` 并 `git push origin main`。
  5. 若已有失败遗留的 Release/草稿，先删除 Release（**不要**加 `--cleanup-tag`）：
     `gh release delete vX.Y.Z --yes`
  6. 移动标签重触发编译：
     `git tag -f vX.Y.Z; git push -f origin vX.Y.Z`
- **`success`**：立即进入步骤 7，并使用 `manage_task`（`list` → `kill`）取消定时任务。

---

## 7. 更新 GitHub Release 发布说明（CI 成功后执行）

> **注意**：`build-apk.yml` 仅在构建成功后创建 Release；若 Release 已存在，工作流会用内置模板覆盖说明。因此**必须在 CI 最终 `success` 之后**再写入功能说明。

1. 读取 CI 自动生成的原始说明（**必须完整保留** APK 文件名、SHA-256 与 `Full Changelog`）：
   ```powershell
   gh release view vX.Y.Z --json url -q .url
   gh release view vX.Y.Z --json body -q .body
   ```
2. 将中文功能说明 + 原始说明全文写入临时文件（例如会话 scratch 目录下的 `release_notes_vX.Y.Z.md`，UTF-8 编码）：
   ```markdown
   ### ✨ 新功能与优化
   - **<功能标题>**：<简洁说明用户可感知的变化与入口路径>
   - **<修复/优化标题>**：<简洁说明修复或性能提升>

   <原样粘贴 CI 生成的 ## AIxPlayer vX.Y.Z / 安装包下载 / SHA-256 / Full Changelog 全文>
   ```
3. 应用并校验更新结果：
   ```powershell
   gh release edit vX.Y.Z --notes-file <path_to_release_notes.md>
   if ($LASTEXITCODE -eq 0) { gh release view vX.Y.Z }
   ```

---

## 8. 最终汇报清单

向用户简洁汇报：
- 本次功能提交与发版提交的 commit hash
- Tag `vX.Y.Z`
- 本地验证结果（`dart analyze` 与 `flutter test` 通过数）
- GitHub Actions 运行链接与结论（以及期间做过的修复，如有）
- GitHub Release 链接（确认已包含新功能说明、APK 与 SHA-256）
- 定时巡检任务已取消（如开启过）
