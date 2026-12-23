<p align="center">
  <img src="assets/AppIcon-preview.png" width="96" alt="CCFDDLReminder 图标">
</p>

# CCFDDLReminder

跨平台（**macOS 原生 Swift + Windows 桌面版**）CCF 会议截止提醒工具，支持菜单栏/任务栏常驻倒计时、**385 个 CCF 会议可视化勾选**与桌面小组件。会议数据来自 [ccfddl.com](https://ccfddl.com)。

[下载安装](https://github.com/lw1912190101/CCFDDLReminder/releases/latest) · [Windows 版说明](windows/README.md) · [版本记录](CHANGELOG.md)

## 功能亮点

- **385 个 CCF 会议可视化库（选会议）**：不用记会议缩写——按 CCF A/B/C 级别、10 大官方学科与搜索浏览全部约 385 个 CCF 会议，直观查看近期截稿并一键勾选加入白名单或黑名单，支持批量勾选。
- **会议山景**　焦点卡片、展开的日程和全彩桌面小组件共用 12 幅离线山景。NeurIPS 对应极光，ICML 对应漓江，CVPR 对应雪峰与缆车。其他会议按简称固定选择画面、色调和取景，同一会议跨年份、投稿轮次与平台保持一致。
- **倒计时与日程**　菜单栏显示最近一项截止。打开面板可以查看投稿阶段、本地截止时间和最后 30 天的进度，下方按日期排列其他日程。macOS 支持浅色和深色外观，按 ⌘F 搜索。展开日程可以查看完整备注、收藏或导出日历文件。
- **精准无漏报解析**：原生抓取解析 `ccfddl.com` RSS，完整支持 `AoE`、`PT`、`ET`、`UTC±H:MM` 等时区与夏令时，自动提取轮次/赛道备注，不再遗漏主截稿日。
- **原生桌面小组件**：macOS 提供 WidgetKit 原生小/中/大三种尺寸，适配透明与着色模式，支持紧迫度进度条、左侧色条、点击直达官网及“仅展示收藏”模式。
- **Windows 完整桌面版（`windows/`）**：内置**任务栏嵌入式倒计时胶囊条**（贴合 Windows 任务栏右下角常驻显示 `ACL 38天`）、**动态数字托盘图标**、385 会议库选择器、桌面悬浮小组件、Windows 通知与开机自启，支持本地 `build_windows.bat` 一键打包 `.exe` 及 GitHub Actions 云端自动构建。
- **原生系统通知与开机自启**：macOS 使用 `UNUserNotificationCenter` 预排未来 7 天每日提醒与 `SMAppService` 登录启动；网络恢复与休眠唤醒后自动重试刷新。

## 勾选后如何查看倒计时

在「选会议」中切到「只关注这些会议」，勾选后打开主面板。「全部」按时间列出已关注会议的未来截止，菜单栏或任务栏显示最近一项。「临近」和通知继续使用设置中的提前提醒天数。

- 勾选「有倒计时」可以只看有匹配日期的会议。默认显示摘要和论文，若要追踪作者答辩或录用通知，可在「筛选规则 → 截止类型」中开启。
- 关注名单优先于级别、学科、关键词和排除名单。清空关注后，原来的筛选规则会恢复。手动隐藏的日期可在「筛选规则」中恢复。
- 当数据源还没有下一轮日期时，App 会保留关注，等同步到新日期后显示。多选时，暂时没有匹配日期的会议列在「全部」列表末尾。

## 系统要求

| 项目 | 要求 |
| --- | --- |
| 处理器 | Apple 芯片 Mac，arm64 |
| 系统 | macOS 14 或更新版本 |
| 外部依赖 | **无**（纯原生 Swift 应用，无需安装 Python 或 Command Line Tools） |

## 下载和安装

1. 打开 [最新版本下载页](https://github.com/lw1912190101/CCFDDLReminder/releases/latest)。
2. 在 **Assets** 中下载 `CCFDDLReminder-版本号-macOS-AppleSilicon.zip`。
3. 解压后将 `CCFDDLReminder.app` 拖到“应用程序”或 `~/Applications`，只保留一份正式安装。
4. 双击启动。应用入口位于屏幕顶部菜单栏，首次启动会自动拉取最新会议数据。
5. 点击菜单栏图标打开面板，或点击右上角齿轮打开 **偏好设置**，配置 CCF 级别、学科领域、白名单、通知时间与开机自启。

### 首次打开的系统提示

当前发布包使用本地签名，尚无 Apple Developer ID 签名或公证。首次打开若遇系统拦截，可参考 [Apple 官方说明](https://support.apple.com/102445) 在“隐私与安全性”中允许打开。

## 添加原生桌面小组件

桌面右键 → **编辑小组件** → 搜索 **CCF** → 选择 **CCF 会议截止提醒** → 添加小、中、大任意尺寸。

小组件默认跟随主应用筛选条件，也可以在 **偏好设置 → 提醒与显示** 中开启“小组件仅展示已收藏会议”。点击小组件中的任意会议即可直达官网。

## 本地数据位置

- 数据与偏好：`~/Library/Application Support/CCFDDLReminder/`
- 小组件缓存：`~/Library/Containers/com.ccfddl.reminder.widget/Data/Library/Application Support/CCFDDLReminder/`

> 从 `1.3.x` 升级到 `2.0.0` 时，原有偏好与会议白名单会自动无缝迁移，并自动清理旧版 `~/Library/LaunchAgents/com.ccfddl.reminder.plist` 定时任务。

## 从源码构建与测试

需要 Xcode：

```sh
git clone https://github.com/lw1912190101/CCFDDLReminder.git
cd CCFDDLReminder
swiftc Shared/SharedModels.swift Shared/CCFDDLParser.swift tests/main.swift -o /tmp/ccfddl-tests && /tmp/ccfddl-tests
bash scripts/make_app.sh
bash install.sh
```

## 项目结构

```text
CCFDDLReminder/       macOS 菜单栏应用、Popover 面板、385 会议库选择器与设置
CCFDDLWidget/         macOS WidgetKit 原生桌面小组件
Shared/               macOS 共享数据模型、筛选、ICS 导出与纯 Swift RSS 解析引擎
windows/              Windows 桌面版（任务栏倒计时条、托盘面板、会议库、悬浮小组件）
scripts/              macOS Xcode 工程生成、构建、图标与发布打包脚本
assets/               应用图标
windows/assets/Landscapes/  两个平台共用的会议山景插图
tests/                macOS Swift 自动化回归测试
.github/workflows/    Windows 自动构建 .exe 工作流
```

## 数据来源

会议数据来自 [ccfddl.com RSS](https://ccfddl.com/conference/deadlines/deadlines_en.xml)。数据可能滞后或变动，投稿前请以会议官网为准。本项目与 CCF 及该网站无官方隶属关系。
