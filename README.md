<p align="center">
  <img src="assets/AppIcon-preview.png" width="96" alt="CCFDDLReminder 图标">
</p>

# CCFDDLReminder

在 **macOS 菜单栏和 Windows 任务栏上方**查看会议和期刊特刊倒计时。内置离线会议库、期刊库和桌面小组件。

[下载安装](https://github.com/lw1912190101/CCFDDLReminder/releases/latest) · [Windows 版说明](windows/README.md) · [版本记录](CHANGELOG.md)

## 3.0.3 使用指南

Windows 倒计时胶囊默认显示在主屏右下角，位于任务栏上方。升级时请先从托盘退出旧版。若看不到胶囊，右键托盘图标，选择「找回倒计时条（主屏右下角）」。详见 [Windows 版说明](windows/README.md)。

### 让特刊自动加入日程

1. 从菜单栏或托盘打开「特刊发现」。搜索刊名、研究方向或征稿标题。只想跟踪某一期时，点星标收藏。想持续收录该刊的开放征稿时，点书签关注期刊。旧版已关注的期刊也会生效。
2. 「截止日历」支持月历、年度时间轴和按类型筛选。特刊的公开截稿日按本地自然日显示，导出为全天事件。征稿时刻或时区可能另有说明，投稿前请打开「征稿原文」核对。手动添加的截止仍按填写的时间提醒。
3. 在「来源状态」查看上次核验时间与失败原因。应用运行且自动更新打开时，约每 6 小时检查一次，失败时提前重试，也可以手动刷新。改期保留前一次日期。网站无法访问时保留上次数据，日期冲突或从列表消失而待核对的条目暂停加入日程。
4. 在提醒设置中选择每日摘要或收藏提醒。收藏的全天特刊按本地提醒时间在提前 3 天、1 天和当天提醒。单独忽略某条即可停止跟踪该期。

自动更新覆盖 [IEEE JSAC](https://www.comsoc.org/publications/journals/ieee-jsac/cfp)、[IEEE TNSM](https://www.comsoc.org/publications/journals/ieee-tnsm/cfp)、[IEEE Internet of Things Journal](https://ieee-iotj.org/special-issues/) 和 [软件学报](https://www.jos.org.cn/jos/news/list?category_id=zkzw)。前三个英文来源中，IoT Journal 按官方列表更新，另两刊与软件学报会比对公告正文。其他已收录征稿按版本更新。找不到某期时仍可手动添加。

### 本机日历、备份与同步

- 「备份与同步」中的本机订阅和文件夹同步默认关闭，互相独立。可直接导出静态 `.ics`，也可以启用只读的 `127.0.0.1` 地址，在同一台电脑的本地日历客户端订阅。应用需保持运行，刷新频率由客户端决定。不要分享私有地址，关闭后旧地址失效。
- 本机快照包括偏好、关注、个人资料和日程。Mac 每天首次运行时自动备份，替换偏好前另存一份，保留最近 30 份自动快照及手动备份。Windows 在偏好变更前保存，保留最近 20 份自动快照，手动快照单独保留。恢复时请检查日期，已连接的同步文件夹也会收到恢复的内容。
- 跨设备使用时，在每台设备选择同一个已同步到本地的文件夹，如 iCloud 云盘、OneDrive 或挂载的 WebDAV。应用会写入 `CCFDDLReminder-sync.json`，由文件夹自身的服务传输。文件包含明文备注和个人日程，请只选择可信的私有文件夹。背景照片、特刊自动检查开关、订阅地址、缓存和窗口位置留在本机。
- 首次连接内容不一致，或检测到两端都已修改时，会暂停并提示选择版本。文件夹同步依赖系统客户端完成上传和下载。离线修改后请等同步完成再到另一台设备编辑。断开连接后保留文件夹里的文件。

### 先试试期刊库

点击面板里的书本图标或「期刊库」，也可以右键菜单栏或托盘图标，选择「浏览期刊库」。两套目录都能离线检索，点击来源可以核对官方原文。

| 目录 | 收录情况 | 示例 |
| --- | --- | --- |
| [CCF 国际期刊第七版](https://www.ccf.org.cn/Academic_Evaluation/By_category/2026-03-31/870181.shtml) | 10 个领域的 291 种期刊，共 295 条分类记录。A 类 37 条、B 类 113 条、C 类 145 条。 | 搜索 `TPAMI`，或选择人工智能和 A 类。 |
| [CCF 计算领域高质量科技期刊分级目录 2025 版](https://www.ccf.org.cn/ccftjgjxskwml/2025-04-16/841096.shtml) | 68 本国内期刊。T1、T2、T3 分别为 19、22、27 本。 | 搜索「计算机学报」或 `11-1826/TP`，也可以按中文、英文筛选。 |

同一本期刊可能在不同学科或目录中出现，363 是记录总数。两套分级体系各自独立。关注期刊不改变已选会议。

- **期刊资料**提供可核验的官网、征稿入口、投稿链接和部分公开指标。点击来源可核对原文。数据随版本更新，未注明年份的指标只反映页面快照。个人补充独立保存，可记录分区、收录、审稿周期、开放获取和费用。
- **未收录的期刊**可手动填写刊名、简称、出版方和网站。SCI、SCIE、EI、CSSCI 等个人标签需要自行核实。删除个人期刊时保留已添加的特刊截止。

### 设置外观

打开「外观」选择跟随系统、暖纸浅色或松墨深色。24 幅山景可按会议切换或固定显示。支持按时段或季节切换，也可以选水墨、纯色、玻璃、极简和自选图片。在小组件设置中选择标准、紧凑或仅特刊布局，并调整字号和背景不透明度。

「随时段」使用本地时间。05 时进入晨曦，09 时进入日光，17 时进入暮色，20 时进入夜幕。预览其他时段不会改动系统时间。WidgetKit 小组件的生效时间取决于系统刷新。

### 截止与提醒

| 想做的事 | 操作 |
| --- | --- |
| 查一场会议的完整日程 | 点击日程行或焦点卡片的「详情」。时间线按届次和学科聚合，包含已过节点、不同投稿轮次和未勾选的截止类型。只有数据源给出时间的节点才显示，开会日期保留来源原文。 |
| 了解 AoE 截止 | 焦点卡片和详情同时显示本地与原始时间。复制和日历导出也保留来源时区。 |
| 添加基金或答辩 | 在 macOS 的「个人日程」或 Windows 的「个人截止」添加名称、本地时间和备注。个人截止绕过会议级别与关注名单筛选，仍可收藏、隐藏和编辑。 |
| 记录会议延期 | 展开日程后修改时间或备注。个人记录独立保存在本机，刷新不会清空。清除本地修改可恢复为官方时间。 |
| 提醒重点投稿 | 收藏相应节点，在提醒设置中单独开启收藏提醒。有准确时刻的日程按实际截止前 72、24、6 和 1 小时提醒，手动隐藏后取消该项分级提醒。 |
| 迁移配置或导出日历 | 在「备份与同步」交换 `preferences.json`，或将当前筛选、收藏中的未来日期批量保存为一个 `.ics`。导入前请备份，文件含个人期刊、特刊截止、外观选择和备注。开机启动和窗口位置留在原设备。 |
| 查找会议 | 用方向预设批量关注，按最近可投时间排序，或搜索 NIPS、Oakland、WebConf 等别名。面板搜索快捷键为 ⌘F 或 Ctrl+F，Esc 收起。 |

- **提醒机制**　分级提醒默认关闭，每日摘要可独立开关。macOS 调用系统通知中心，预排最近 56 个收藏提醒和未来 7 天的每日摘要。Windows 需应用在托盘运行，每分钟检查，唤醒后补发最近一个已到达的档位。实际送达受系统通知权限与专注模式影响。
- **会议数据**　首次离线可浏览内置目录，首次联网后才有官方截止。主源不可用时尝试 [GitHub 上的同源 RSS](https://raw.githubusercontent.com/ccfddl/ccfddl.github.io/page/conference/deadlines/deadlines_en.xml)，失败时保留原缓存。旧版 FSE、SEC 选择会展开为不同学科的同名会议。若上游更换某条记录的 GUID，请核对该项的本地修改和收藏。
- **界面与小组件**　macOS 提供原生 WidgetKit 小组件，Windows 提供托盘、任务栏倒计时条和可拖动的桌面小组件。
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

桌面右键 → **编辑小组件** → 搜索 **CCF** → 选择 **CCF 会议截止提醒** 或 **CCF 期刊特刊** → 添加小、中、大任意尺寸。

小组件默认跟随主应用筛选，可以在「桌面小组件」设为优先显示收藏。特刊组件显示已纳入日程的特刊。小组件中如无数据，请先打开应用并检查关注、收藏及筛选设置。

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

- `bash scripts/test.sh` 检查版本、Swift 和 Node 核心逻辑、模拟 Electron 通信，按内置会议库逐项对比两端山景，还会测试征稿解析、本机日历、快照恢复和跨平台共享文件。界面回归测试见 [Windows 说明](windows/README.md)。
- `python3 scripts/version.py 3.0.3` 以主应用的 Info.plist 为基准，递增构建号并同步小组件与 Windows 版本。`python3 scripts/version.py --check` 可检查一致性。
- `bash scripts/icons.sh` 从 Swift 绘制代码生成两端图标。修改工程资源清单后运行 `python3 scripts/generate_xcodeproj.py`。
- 发布前可用以下命令从同一份 RSS 更新离线目录。快照只包含公开目录和来源，避免把用户配置和会过期的个人日程放入安装包。

```sh
tmp="$(mktemp -d)"
curl -fsSL --compressed https://ccfddl.com/conference/deadlines/deadlines_en.xml -o "$tmp/feed.xml"
swiftc -parse-as-library Shared/SharedModels.swift Shared/CCFDDLParser.swift scripts/baseline.swift -o "$tmp/baseline"
"$tmp/baseline" "$tmp/feed.xml" windows/assets/baseline.json
```

### 维护离线期刊目录

两端从 `windows/assets/` 加载同一份数据。用上方两个官方来源下载第七版勘误后的 PDF 和 2025 年 4 月 16 日的完整 HTML，分别运行以下命令。仅国际期刊的提取脚本需要额外安装 `pdfplumber==0.11.9`。用户安装和运行应用时无需该依赖。

```sh
python3 scripts/update_journals.py /path/to/ccf.pdf
python3 scripts/update_domestic_journals.py /path/to/ccf.html
bash scripts/test.sh
```

脚本会校验版本、分级和条目数。PDF 或目录结构变动时，应当先对照新版原文核对解析规则、刊号和分级，再更新快照与测试。保留稳定的条目标识，避免影响已有关注和特刊关联。

### 更新特刊和资料快照

[期刊资料来源与核对说明](JOURNAL_SOURCES.md)

`windows/assets/issues.json` 和 `windows/assets/journal-links.json` 由两端共用。保留期刊目录 ID、来源、核验日期和稳定的特刊 ID。人工条目应在征稿原文中核对全文截稿日，排除摘要、录用和终稿等其他日期。自动来源需要同步维护 `Shared/IssueFeed.swift` 与 `windows/src/issues.js` 的解析规则、域名限制和离线回归用例。指标仅填入有出处的数值，年度缺失时留空。

## 项目结构

```text
CCFDDLReminder/       macOS 菜单栏应用、Popover 面板、会议库、期刊库与设置
CCFDDLWidget/         macOS WidgetKit 原生桌面小组件
Shared/               macOS 共享数据模型、筛选、ICS 导出与纯 Swift RSS 解析引擎
windows/              Windows 桌面版（任务栏倒计时条、托盘面板、会议库、期刊库、悬浮小组件）
scripts/              macOS Xcode 工程生成、构建、图标与发布打包脚本
assets/               应用图标
windows/assets/Landscapes/  两个平台共用的会议山景插图
tests/                macOS Swift 自动化回归测试
.github/workflows/    双端测试、macOS 编译校验与 Windows 发布构建
```

## 数据来源

会议数据来自 [ccfddl.com RSS](https://ccfddl.com/conference/deadlines/deadlines_en.xml)。数据可能滞后或变动，投稿前请以会议官网为准。本项目与 CCF 及该网站无官方隶属关系。
