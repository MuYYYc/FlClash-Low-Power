# FlClash Low-Power

FlClash 低功耗 Fork，基于 [FlClash v0.9.6-pre.3+1](https://github.com/concord-net/FlClash/releases/tag/v0.9.6-pre.3+1)，面向 macOS 长时间后台运行优化。

## 合入的 PR

| 来源 | 内容 |
|------|------|
| #2201 | 托盘标题去重，关闭网速时取消流量订阅 |
| #2186 部分 | 隐藏窗口暂停每秒核心 IPC + 流量日志静默 |
| #1826 | 原为点击托盘切换显示/隐藏；现为左键显示／聚焦、右键打开菜单 |
| #2817 | 托盘网速文字随非活动显示器的菜单栏变暗 |
| #2879 | Windows 热点走 TUN，仅在管理热点时持续检查 |
| #2237 | TUN `auto-detect-interface` JSON 序列化修复 |
| #2238 | 关闭 IPv6 时清除 TUN IPv6 地址 |
| #2170 | 取消 99 小时运行时间上限 |

### 自研改动

| 内容 |
|------|
| 停止代理后延迟 10 秒再清流量（可确认本次流量后再归零） |
| 完全看不见才停界面刷新，窗口露出一角或只失去焦点仍刷新 |
| 亮屏但窗口不可见时，只为已开启的托盘网速订阅流量变化；锁屏／熄屏连这项也停 |
| 右键“管理节点…”直接进入代理页，不监听节点和延迟变化；低频操作收入“更多” |
| 请求、日志和 DNS 保持采集，隐藏时停止展示刷新；有界历史使用环形缓冲 |
| 采用上游 Concord 内核、流量统计与可选的 Tailscale 集成 |
| `resetTraffic` 全链路 async，防止重启时异步竞态 |
| Provider dispose 时取消定时器 |
| 关于页显示 Low Power · Muyu，并链接到本分支 |
| 副模块 URL HTTPS（无需 SSH key） |
| `.gitignore` 忽略 `**/.gradle/` |

## 分支布局

```
Muyu-Chen/FlClash-Low-Power (fork):
  main     → 低功耗版（即本分支），clone 即可编译
  upstream → 上游 main 镜像，用于 diff/对照

本地:
  macos-low-power → 开发分支，所有改动在此
```

## 合入上游新版本

使用合并保留低功耗分支的提交历史，并按新版架构核对本分支功能：

```bash
git fetch origin --tags
git merge v0.9.6-pre.3+1
git submodule update --init --recursive
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze --no-fatal-infos
dart run tool/test.dart
bash macos/packaging/release_arm64.sh
```

沿用上游新请求页、界面性能优化、原生窗口层与 TUN 修复，不恢复旧连接页或旧平台插件。
托盘标题去重、失败可重试与模板图淡化适配到 Rust 托盘。检查和下载使用本 fork 的 release；
macOS 仍由 release 页面手动下载，不在应用内替换安装。旧 Go 内核的 DOMAIN-SUFFIX 优化只留本地，不参与 Concord 构建。
升级后运行完整回归，实际离电功耗另行测量，不由测试通过推断。

## 编译

需要 Xcode、Flutter 3.50.2（见 `.fvmrc`）、Go 1.27 和 Rust 1.100.0（原生插件另有独立版本锁）。macOS 插件使用 Swift Package Manager。

```bash
# 初始化
git submodule update --init --recursive  # 已 HTTPS URL，无需 SSH key
flutter pub get
dart run build_runner build

# 编译 macOS Release（Apple Silicon only，无 PRE 标志）
bash macos/packaging/release_arm64.sh

# 产物
dist/macos-arm64/FlClash-0.9.6.app.zip  → FlClash.app
```

详细环境安装和卸载见 `low-power-doc/`。

## 与上游 dist 产物的区别

| 项目 | 上游 | Low-Power Fork |
|------|------|----------------|
| 发布渠道 | 正式版与 pre 分开 | 本地包无预览标识（`APP_ENV=stable`），源码基线见页首 |
| 托盘标题去重 | 支持 | 失败后仍可重试，随菜单栏淡化 |
| 隐藏窗口刷新 | 按需订阅 | 结合主窗口遮挡和屏幕状态，隐藏时按需订阅网速变化 |
| 隐藏页面事件展示刷新 | 部分暂停 | 隐藏时延迟刷新，返回后读取最新记录 |
| 满容量历史记录追加 | 移动旧元素 | 环形缓冲，O(1) |
| 停止代理后流量归零 | 立即 | 延迟 10 秒 |
| 运行时间上限 | 999:59:59 | 无 |
| macOS 本地打包 | 分架构 DMG | Apple Silicon-only `.app.zip` |
| TUN 配置和连接排序 | 上游实现 | 沿用上游实现 |
| 更新源 | 作者仓库 | 本 fork |
