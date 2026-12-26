"""Build a shareable release ZIP containing the app and installation notes."""
import hashlib
import plistlib
import subprocess
import tempfile
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
info = plistlib.loads((root / "CCFDDLReminder/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
repo = info["GitHubRepository"]
name = f"CCFDDLReminder-{version}-macOS-AppleSilicon"
source = root / ".build-artifacts.noindex" / f"{name}.zip"
output = root / "releases" / f"{name}.zip"
output.parent.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(prefix="ccfddl-release-") as temp:
    staging = Path(temp) / name
    staging.mkdir()
    subprocess.run(["ditto", "-x", "-k", str(source), str(staging)], check=True)
    app = staging / "CCFDDLReminder.app"
    try:
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
        (staging / "安装与使用说明.txt").write_text(
            f"CCFDDLReminder {version}\n\n"
            "纯原生 macOS 应用，支持 Apple 芯片 Mac（macOS 14+），无需 Python 或额外运行环境。\n"
            "将应用拖入应用程序文件夹，启动后点击顶部菜单栏图标即可搜索、筛选、收藏会议。\n"
            "打开特刊发现，关注期刊或收藏单期即可加入日历。标有自动的来源约每 6 小时检查一次。\n"
            "公开截稿日按全天显示，投稿前请核对征稿原文。备份与同步中可恢复偏好、选择私有同步文件夹或开启本机日历订阅。\n"
            "外观提供 24 幅山景和自选图片，可调整桌面小组件的字号、背景和布局。\n"
            "桌面右键 → 编辑小组件 → 搜索 CCF 添加原生小组件，点击任意会议直达官网。\n"
            "菜单栏右键“检查软件更新”可获取新版。退出后替换原应用可保留偏好与收藏。\n"
            "本包采用本地签名，未经过 Apple 公证。首次打开提示请参阅 Apple 官方说明：\n"
            "https://support.apple.com/102445\n\n"
            f"项目与完整说明：https://github.com/{repo}\n"
            f"最新版本：https://github.com/{repo}/releases/latest\n",
            encoding="utf-8",
        )
        subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(staging), str(output)], check=True)
        with zipfile.ZipFile(output) as archive:
            assert archive.testzip() is None
            assert not any(Path(n).name in {"preferences.json", "conferences.json"} for n in archive.namelist())
    finally:
        subprocess.run(["pluginkit", "-r", str(app / "Contents/PlugIns/CCFDDLWidget.appex")], capture_output=True)
        subprocess.run(["/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", "-u", str(app)], capture_output=True)
output.with_suffix(".zip.sha256").write_text(f"{hashlib.sha256(output.read_bytes()).hexdigest()}  {output.name}\n")
print(output)
