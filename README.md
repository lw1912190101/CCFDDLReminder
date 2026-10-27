<p align="center">
  <img src="assets/AppIcon-preview.png" width="96" alt="CCFDDLReminder 图标">
</p>

# CCFDDLReminder

macOS 菜单栏会议截止提醒工具，带 **WidgetKit 原生桌面小组件**。会议数据来自 [ccfddl.com](https://ccfddl.com)。

[下载安装](https://github.com/lw1912190101/CCFDDLReminder/releases/latest) · [版本记录](CHANGELOG.md)

## 功能

- 菜单栏显示近期截止日期和倒计时。
- 原生桌面小组件支持小、中、大三种尺寸，适配透明、着色及深浅色外观。
- 按 CCF A/B/C 级别、研究关键词、截止类型及会议黑白名单筛选。
- 截止时间按本机时区显示，不足一天显示小时或分钟。
- 每日定时更新会议数据，可设置通知时间与提前提醒天数。
- 检查 GitHub 软件更新；可选择每天自动检查，发现新版本主动提醒，并打开下载页。
- 数据与设置保存在本机，未包含作者的会议偏好或缓存。

## 系统要求

| 项目 | 要求 |
| --- | --- |
| 处理器 | Apple 芯片 Mac，arm64 |
| 系统 | macOS 14 或更新版本；本地验证环境为 macOS 27.2 |
| 数据更新 | 网络连接与可用的 `/usr/bin/python3` |
| 软件更新检查 | 能访问 GitHub API |

当前下载包不支持 Intel Mac 或 Windows。接收者无需安装完整 Xcode，但如果 `/usr/bin/python3` 不可用，需要安装 Apple Command Line Tools。

## 下载和安装

1. 打开 [最新版本下载页](https://github.com/lw1912190101/CCFDDLReminder/releases/latest)。
2. 在 **Assets** 中下载 `CCFDDLReminder-版本号-macOS-AppleSilicon.zip`。`Source code` 是源码，不是安装包。
3. 解压后，将 `CCFDDLReminder.app` 拖到“应用程序”，也可以放到当前用户的 `~/Applications`。只保留一份正式安装。
4. 双击启动。应用入口位于屏幕顶部菜单栏，没有常驻 Dock 图标。
5. 点击菜单栏图标 → **立即更新数据**，完成首次会议数据获取。
6. 打开 **偏好设置**，选择关心的会议级别、截止类型和研究方向。

### 首次打开的系统提示

当前发布包使用本地签名，尚无 Apple Developer ID 签名或公证。macOS 可能阻止首次启动。请先确认下载来自本仓库，按 [Apple 官方说明](https://support.apple.com/102445) 中“隐私与安全性”的应用打开方式处理。无需关闭全局系统安全保护。

### Python 依赖

若数据更新失败且系统没有 Python 3，可以在“终端”运行：

```sh
xcode-select --install
```

按 Apple 安装提示完成 Command Line Tools 安装，随后重新启动应用并更新数据。Python 脚本仅使用标准库，无需额外安装 pip 包。

## 添加原生桌面小组件

桌面右键 → **编辑小组件** → 搜索 **CCF** → 选择 **CCF 会议截止提醒** → 添加喜欢的尺寸。

小组件跟随主应用的筛选条件显示未来截止日期。主应用退出后，小组件仍由 macOS 管理；系统决定实际刷新时机。通知提前天数只影响临近提醒，不限制小组件显示的未来会议范围。

## 更新软件

从 **1.3.0** 起：

1. 点击菜单栏图标 → **检查软件更新…**。
2. 发现新版时，点击 **打开下载页**，在 GitHub Releases 下载新 ZIP。
3. 从菜单栏退出应用，将新版拖到原安装位置，确认替换，再启动。

应用也会每天自动检查一次；可在 **偏好设置 → 软件更新** 中关闭。自动检查只在应用运行时进行，发现新版本才提示；不会自动替换应用。

会议缓存和偏好位于应用包以外，正常替换应用会保留它们。**1.2.x 用户需先从 Releases 手动安装一次 1.3.0**，才能获得更新检查入口。

“立即更新数据”用于刷新会议截止日期，与“检查软件更新”不同。

## 常见问题

**安装后找不到小组件**

确认应用已移到固定安装位置并至少启动一次，关闭后重新打开“编辑小组件”。只保留一份 `.app`，不要从源码构建目录或解压目录长期运行副本。系统仍未识别时，可退出登录后重试。

**升级后小组件空白或显示旧版布局**

先确认菜单栏里的数据更新正常，再移除旧小组件并重新添加。WidgetKit 刷新存在系统调度延迟。当前版本采用适用于本地签名的扩展沙盒缓存同步方式，尚未在所有 macOS 版本或其他 Mac 上验证。

**为什么搜索到重复应用**

系统会索引多份完整 `.app`。将应用安装到固定位置后，删除解压目录中的应用副本，保留 ZIP 备份即可。本项目构建脚本会清理临时应用，并把构建 ZIP 放进不参与搜索的目录。

## 本地数据与后台任务

- 数据和偏好：`~/Library/Application Support/CCFDDLReminder/`
- 小组件缓存：`~/Library/Containers/com.ccfddl.reminder.widget/Data/Library/Application Support/CCFDDLReminder/`
- 每日任务：`~/Library/LaunchAgents/com.ccfddl.reminder.plist`

首次运行会为当前用户安装每日更新任务；“退出”只关闭菜单栏进程，不取消每日任务。卸载时，先退出应用，再卸载任务：

```sh
launchctl unload "$HOME/Library/LaunchAgents/com.ccfddl.reminder.plist"
```

之后删除该 plist 和应用。数据目录可自行选择保留或删除。

## 从源码构建

需要适用的 Xcode 和 Command Line Tools：

```sh
git clone https://github.com/lw1912190101/CCFDDLReminder.git
cd CCFDDLReminder
bash scripts/make_app.sh
bash install.sh
```

构建 ZIP 位于 `.build-artifacts.noindex/`，安装脚本备份旧版后替换 `~/Applications/CCFDDLReminder.app`。不要直接运行生成的临时构建副本。

### 测试

```sh
python3 -m unittest discover -s tests -v
swiftc Shared/SharedModels.swift tests/main.swift -o /tmp/ccfddl-tests
/tmp/ccfddl-tests
```

### 项目结构

```text
CCFDDLReminder/       菜单栏应用、设置与软件更新检查
CCFDDLWidget/         原生小组件与外观布局
Shared/              数据模型、筛选与版本比较
scripts/             数据抓取、构建、图标与发布打包
assets/              应用图标
tests/               回归检查
```

### 发布新版本

维护者同步更新主应用与小组件 `Info.plist` 的版本号和构建号，更新 `CHANGELOG.md`，提交修改后运行：

```sh
bash scripts/publish_release.sh
```

脚本执行测试、构建、打包，推送 main 与版本标签并创建 GitHub Release；需要已登录且有仓库写权限的 GitHub CLI。发布到 GitHub 的新稳定版会被应用的更新检查发现。发布脚本不进行 Apple 公证。

## 数据来源

会议数据来自 [ccfddl.com RSS](https://ccfddl.com/conference/deadlines/deadlines_en.xml)。数据可能滞后或变动，投稿前请以会议官网为准。本项目与 CCF 及该网站无官方隶属关系。
