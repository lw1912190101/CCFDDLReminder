<p align="center">
  <img src="assets/AppIcon-preview.png" width="96" alt="CCFDDLReminder 图标">
</p>

# CCFDDLReminder

跨平台（**macOS 原生 Swift + Windows 桌面版**）CCF 会议截止提醒工具，支持菜单栏/任务栏常驻倒计时、**可离线浏览的会议库**与桌面小组件。会议数据来自 [ccfddl.com](https://ccfddl.com)。

[下载安装](https://github.com/lw1912190101/CCFDDLReminder/releases/latest) · [Windows 版说明](windows/README.md) · [版本记录](CHANGELOG.md)

## 2.5.0 使用指南

| 想做的事 | 操作 |
| --- | --- |
| 查一场会议的完整日程 | 点击日程行或焦点卡片的「详情」。时间线按届次和学科聚合，包含已过节点、不同投稿轮次和未勾选的截止类型。只有数据源给出时间的节点才显示，开会日期保留来源原文。 |
| 了解 AoE 截止 | 焦点卡片和详情同时显示本地与原始时间。复制和日历导出也保留来源时区。 |
| 添加基金、特刊或答辩 | 在 macOS 的「个人日程」或 Windows 的「个人截止」添加名称、本地时间和备注。个人截止绕过会议级别与关注名单筛选，仍可收藏、隐藏和编辑。 |
| 记录会议延期 | 展开日程后修改时间或备注。个人记录独立保存在本机，刷新不会清空。清除本地修改可恢复为官方时间。 |
| 提醒重点投稿 | 收藏相应节点，在提醒设置中单独开启收藏提醒。按实际截止前 72、24、6 和 1 小时提醒，手动隐藏后取消该项分级提醒。 |
| 迁移配置或导出日历 | 在 macOS 的「个人日程」或 Windows 的「导入与导出」交换 `preferences.json`，或将当前筛选、收藏中的未来日期批量保存为一个 `.ics`。导入前请备份，文件含个人备注。开机启动和窗口位置留在原设备。 |
| 查找会议 | 用方向预设批量关注，按最近可投时间排序，或搜索 NIPS、Oakland、WebConf 等别名。面板搜索快捷键为 ⌘F 或 Ctrl+F，Esc 收起。 |

- **提醒机制**　分级提醒默认关闭，每日摘要可独立开关。macOS 调用系统通知中心，预排最近 56 个收藏提醒和未来 7 天的每日摘要。Windows 需应用在托盘运行，每分钟检查，唤醒后补发最近一个已到达的档位。实际送达受系统通知权限与专注模式影响。
- **会议数据**　首次离线可浏览内置目录，首次联网后才有官方截止。主源不可用时尝试 [GitHub 上的同源 RSS](https://raw.githubusercontent.com/ccfddl/ccfddl.github.io/page/conference/deadlines/deadlines_en.xml)，失败时保留原缓存。旧版 FSE、SEC 选择会展开为不同学科的同名会议。若上游更换某条记录的 GUID，请核对该项的本地修改和收藏。
- **界面与小组件**　浅色、深色和跟随系统三种外观，可切换山景日期卡或极简日期块。两个平台共用 12 幅离线山景，按会议简称固定取景。macOS 提供原生 WidgetKit 小组件，Windows 提供托盘、任务栏倒计时条和可拖动的桌面小组件。
- **日历文件**　每项事件从截止前一小时开始，结束于截止时刻。导出的日历是快照，之后官网改期时需重新核对日期。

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

小组件默认跟随主应用筛选条件，也可以在 **偏好设置 → 提醒与显示** 中开启“小组件仅展示已收藏会议”。点按带链接的会议可以打开官网，空态可直接打开主面板。

## 本地数据位置

- 数据与偏好：`~/Library/Application Support/CCFDDLReminder/`
- 小组件缓存：`~/Library/Containers/com.ccfddl.reminder.widget/Data/Library/Application Support/CCFDDLReminder/`

> 从 `1.3.x` 升级到 `2.0.0` 时，原有偏好与会议白名单会自动无缝迁移，并自动清理旧版 `~/Library/LaunchAgents/com.ccfddl.reminder.plist` 定时任务。

## 从源码构建与测试

构建 macOS 应用需 Xcode 或提供兼容 SwiftUI SDK 的 Command Line Tools。运行完整测试还需 Node.js 22 和 Python 3。

```sh
git clone https://github.com/lw1912190101/CCFDDLReminder.git
cd CCFDDLReminder
bash scripts/test.sh
bash scripts/make_app.sh
bash install.sh
```

### 维护与发布

- `bash scripts/test.sh` 检查版本、Swift 和 Node 核心逻辑、模拟 Electron 通信，按内置会议库逐项对比两端山景。界面回归测试见 [Windows 说明](windows/README.md)。
- `python3 scripts/version.py 2.5.1` 以主应用的 Info.plist 为基准，递增构建号并同步小组件与 Windows 版本。`python3 scripts/version.py --check` 可检查一致性。
- `bash scripts/icons.sh` 从 Swift 绘制代码生成两端图标。修改工程资源清单后运行 `python3 scripts/generate_xcodeproj.py`。
- 发布前可用以下命令从同一份 RSS 更新离线目录。快照只包含公开目录和来源，避免把用户配置和会过期的个人日程放入安装包。

```sh
tmp="$(mktemp -d)"
curl -fsSL --compressed https://ccfddl.com/conference/deadlines/deadlines_en.xml -o "$tmp/feed.xml"
swiftc -parse-as-library Shared/SharedModels.swift Shared/CCFDDLParser.swift scripts/baseline.swift -o "$tmp/baseline"
"$tmp/baseline" "$tmp/feed.xml" windows/assets/baseline.json
```

## 项目结构

```text
CCFDDLReminder/       macOS 菜单栏应用、Popover 面板、会议库选择器与设置
CCFDDLWidget/         macOS WidgetKit 原生桌面小组件
Shared/               macOS 共享数据模型、筛选、ICS 导出与纯 Swift RSS 解析引擎
windows/              Windows 桌面版（任务栏倒计时条、托盘面板、会议库、悬浮小组件）
scripts/              macOS Xcode 工程生成、构建、图标与发布打包脚本
assets/               应用图标
windows/assets/Landscapes/  两个平台共用的会议山景插图
tests/                macOS Swift 自动化回归测试
.github/workflows/    双端测试、macOS 编译校验与 Windows 发布构建
```

## 数据来源

会议数据来自 [ccfddl.com RSS](https://ccfddl.com/conference/deadlines/deadlines_en.xml)。数据可能滞后或变动，投稿前请以会议官网为准。本项目与 CCF 及该网站无官方隶属关系。
