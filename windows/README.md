# CCFDDLReminder for Windows

Windows 10 / 11 桌面 CCF 会议截止提醒工具，与 macOS 原生版保持完整功能对齐。

## 核心特性

- **Windows 任务栏倒计时胶囊条（默认开启）**：贴合 Windows 任务栏右下角常驻显示「会议简称 + 倒计时」（如 `ACL 38天`），自动适配深浅色任务栏，支持拖动调整位置，左键直接展开会议面板。
- **动态数字系统托盘图标**：托盘图标实时绘制临近剩余天数/小时数字与红/橙/蓝紧迫度徽章，悬停显示前 3 场会议详情。
- **385 个 CCF 会议可视化选择界面**：无需记忆会议缩写，按 CCF A/B/C 级别、10 大官方学科和搜索浏览全部约 385 个 CCF 会议，一键勾选加入白名单或黑名单。
- **现代焦点面板 & 桌面悬浮小组件**：首屏焦点倒计时大卡片（带进度条）、时间分组、可展开详情、收藏置顶、一键导出 `.ics` 加入 Outlook / Windows 日历，以及小/中/大三种尺寸的可选桌面悬浮小组件。
- **Windows 原生通知与开机自启**：每日定时弹出 Windows 系统通知（点击直达会议官网），支持开机自启与 GitHub 版本更新检查。

## 运行与打包

需要 Windows 上安装 [Node.js 18+](https://nodejs.org/)：

```bat
cd windows
npm install
npm start
```

### 一键构建 `.exe` 安装包与便携版

双击运行 `build_windows.bat`，或在终端执行：

```bat
cd windows
build_windows.bat
```

打包产物位于 `windows/dist/`（包含 NSIS 安装程序与单文件绿色便携版）。仓库同时配置了 GitHub Actions（`.github/workflows/build-windows.yml`），推送到 GitHub 后可自动在云端 Windows 环境中构建 `.exe` 成品供直接下载。
