# CCFDDLReminder for Windows

适用于 Windows 10 / 11 x64。使用安装版或便携版即可启动，无需额外安装 Node.js。主要操作见 [使用指南](../README.md)。

## 桌面操作

- 通过托盘右键或面板底部的「期刊库」浏览国际和国内期刊。点击书签关注后，开放的特刊会自动加入截止日历。也可从「特刊发现」单独收藏或忽略某一期，未覆盖的公告仍可手动填写。个人标签需要手动维护。
- 「外观」支持浅色、深色、跟随系统，24 幅山景、时段、四季、水墨、纯色、玻璃、极简与自选背景。桌面小组件可单独调整字号、透明度和布局。

- 任务栏倒计时条默认开启。点击可打开面板，悬停后拖动左侧手柄调整位置。断开外接显示器后，窗口会回到可见屏幕。设置中可分别重置任务栏条和桌面小组件位置。
- 在托盘面板按 Ctrl+F 搜索，按 Esc 收起搜索或关闭面板。点击日程展开时间线和本地修改，点官网按钮访问会议网站。
- 设置中的「个人截止」用于添加与管理个人事项。「备份与同步」支持快照恢复、跨平台文件夹同步和本机日历订阅。日历也可以静态导出。配置与缓存位于 Electron 用户数据目录，默认在 `%APPDATA%\CCFDDLReminder` 下。
- 收藏提醒需要程序常驻托盘，并在 Windows 系统设置中允许通知。睡眠后会补发最近一档提醒。

## 运行与打包

开发环境使用 [Node.js 22](https://nodejs.org/)。下面的测试使用临时目录和固定样例，不会更改日常设置。

```bat
cd windows
npm ci
npm test
npx playwright install --only-shell chromium
npm run test:ui
npm start
```

### 一键构建 `.exe` 安装包与便携版

双击运行 `build_windows.bat`，或在终端执行：

```bat
cd windows
build_windows.bat
```

打包产物位于 `windows/dist/`（包含 NSIS 安装程序与单文件绿色便携版）。仓库同时配置了 GitHub Actions（`.github/workflows/build-windows.yml`），发布 Release 或手动触发时会在 Windows 环境生成两种 `.exe`。日常 push 和 PR 触发独立的编译与回归测试。
