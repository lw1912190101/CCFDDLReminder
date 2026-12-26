#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
生成 Xcode 工程文件 project.pbxproj
包含两个 target：
  - CCFDDLReminder（主 App，菜单栏应用）
  - CCFDDLWidget（Widget Extension）
"""

import hashlib
import os

PROJECT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def uid(key):
    """生成 24 位十六进制 UUID（基于字符串的确定性哈希）"""
    h = hashlib.md5(key.encode()).hexdigest().upper()
    return h[:24]

# ============ 源文件清单 ============
# 主 App target 源文件
APP_SOURCES = [
    "CCFDDLReminder/main.swift",
    "CCFDDLReminder/AppDelegate.swift",
    "CCFDDLReminder/Models.swift",
    "CCFDDLReminder/MenuBarPopoverView.swift",
    "CCFDDLReminder/ConferenceCatalogView.swift",
    "CCFDDLReminder/JournalCatalogView.swift",
    "CCFDDLReminder/SettingsView.swift",
    "CCFDDLReminder/CalendarServer.swift",
    "CCFDDLReminder/DeadlineCalendarView.swift",
    "CCFDDLReminder/IssueDiscoveryView.swift",
    "CCFDDLReminder/JournalProfileView.swift",
    "CCFDDLReminder/LocalServices.swift",
    "CCFDDLReminder/SyncSettingsView.swift",
    "CCFDDLReminder/WidgetSettingsView.swift",
]
# 共享源文件（主 App 和 Widget 都编译）
SHARED_SOURCES = [
    "Shared/SharedModels.swift",
    "Shared/ConferenceScenery.swift",
]
# 仅主 App 编译的 Shared 模块（RSS 解析）
APP_SHARED_SOURCES = [
    "Shared/CCFDDLParser.swift",
    "Shared/IssueFeed.swift",
    "Shared/IssueSchedule.swift",
    "Shared/PreferenceStorage.swift",
]
# Widget target 源文件
WIDGET_SOURCES = [
    "CCFDDLWidget/CCFDDLWidget.swift",
]

# ============ 对象 ============
objects = {}

def add(obj_id, **kwargs):
    objects[obj_id] = kwargs
    return obj_id

# 文件引用
def file_ref(path, name=None):
    fid = uid(f"fileref-{path}")
    name = name or os.path.basename(path)
    ext = os.path.splitext(path)[1]
    if ext == ".swift":
        objects[fid] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "sourcecode.swift",
            "path": os.path.basename(path),
            "sourceTree": "<group>",
        }
    elif ext == ".plist":
        objects[fid] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "text.plist.xml",
            "path": os.path.basename(path),
            "sourceTree": "<group>",
        }
    elif ext == ".entitlements":
        objects[fid] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "text.plist.entitlements",
            "path": os.path.basename(path),
            "sourceTree": "<group>",
        }
    return fid

# ============ 构建所有文件引用 ============
app_file_refs = []
for path in APP_SOURCES:
    ref = file_ref(path)
    app_file_refs.append(ref)

shared_file_refs = []
for path in SHARED_SOURCES:
    ref = file_ref(path)
    shared_file_refs.append(ref)

app_shared_file_refs = []
for path in APP_SHARED_SOURCES:
    ref = file_ref(path)
    app_shared_file_refs.append(ref)

widget_file_refs = []
for path in WIDGET_SOURCES:
    ref = file_ref(path)
    widget_file_refs.append(ref)

# Info.plist 引用
app_info_ref = uid("fileref-Resources/Info.plist")
objects[app_info_ref] = {
    "isa": "PBXFileReference",
    "lastKnownFileType": "text.plist.xml",
    "path": "Info.plist",
    "sourceTree": "<group>",
}

widget_info_ref = uid("fileref-CCFDDLWidget/Info.plist")
objects[widget_info_ref] = {
    "isa": "PBXFileReference",
    "lastKnownFileType": "text.plist.xml",
    "path": "Info.plist",
    "sourceTree": "<group>",
}

app_entitlements_ref = uid("fileref-CCFDDLReminder.entitlements")
objects[app_entitlements_ref] = {
    "isa": "PBXFileReference",
    "lastKnownFileType": "text.plist.entitlements",
    "path": "CCFDDLReminder.entitlements",
    "sourceTree": "<group>",
}
widget_entitlements_ref = uid("fileref-CCFDDLWidget.entitlements")
objects[widget_entitlements_ref] = {
    "isa": "PBXFileReference",
    "lastKnownFileType": "text.plist.entitlements",
    "path": "CCFDDLWidget.entitlements",
    "sourceTree": "<group>",
}

# 主 App 产物（.app）
app_product_ref = uid("product-CCFDDLReminder.app")
objects[app_product_ref] = {
    "isa": "PBXFileReference",
    "explicitFileType": "wrapper.application",
    "includeInIndex": "0",
    "path": "CCFDDLReminder.app",
    "sourceTree": "BUILT_PRODUCTS_DIR",
}

# Widget 产物（.appex）
widget_product_ref = uid("product-CCFDDLWidget.appex")
objects[widget_product_ref] = {
    "isa": "PBXFileReference",
    "explicitFileType": "wrapper.app-extension",
    "includeInIndex": "0",
    "path": "CCFDDLWidget.appex",
    "sourceTree": "BUILT_PRODUCTS_DIR",
}

# ============ Groups ============
main_group = uid("group-main")
objects[main_group] = {
    "isa": "PBXGroup",
    "children": [],  # 后面填充
    "sourceTree": "<group>",
}

products_group = uid("group-products")
objects[products_group] = {
    "isa": "PBXGroup",
    "children": [app_product_ref, widget_product_ref],
    "name": "Products",
    "sourceTree": "<group>",
}

app_group = uid("group-app")
objects[app_group] = {
    "isa": "PBXGroup",
    "children": app_file_refs + [app_info_ref, app_entitlements_ref],
    "path": "CCFDDLReminder",
    "sourceTree": "<group>",
}

widget_group = uid("group-widget")
objects[widget_group] = {
    "isa": "PBXGroup",
    "children": widget_file_refs + [widget_info_ref, widget_entitlements_ref],
    "path": "CCFDDLWidget",
    "sourceTree": "<group>",
}

shared_group = uid("group-shared")
objects[shared_group] = {
    "isa": "PBXGroup",
    "children": shared_file_refs + app_shared_file_refs,
    "path": "Shared",
    "sourceTree": "<group>",
}

objects[main_group]["children"] = [app_group, widget_group, shared_group, products_group]

# ============ Build Phases ============

def sources_phase(files, name):
    pid = uid(f"phase-sources-{name}")
    build_files = []
    for fref in files:
        bfid = uid(f"buildfile-{fref}-{name}")
        objects[bfid] = {
            "isa": "PBXBuildFile",
            "fileRef": fref,
        }
        build_files.append(bfid)
    objects[pid] = {
        "isa": "PBXSourcesBuildPhase",
        "buildActionMask": "2147483647",
        "files": build_files,
        "runOnlyForDeploymentPostprocessing": "0",
    }
    return pid

def resources_phase(name, files):
    pid = uid(f"phase-resources-{name}")
    build_files = []
    for fref in files:
        bfid = uid(f"buildfile-res-{fref}-{name}")
        objects[bfid] = {
            "isa": "PBXBuildFile",
            "fileRef": fref,
        }
        build_files.append(bfid)
    objects[pid] = {
        "isa": "PBXResourcesBuildPhase",
        "buildActionMask": "2147483647",
        "files": build_files,
        "runOnlyForDeploymentPostprocessing": "0",
    }
    return pid

def frameworks_phase(name):
    pid = uid(f"phase-frameworks-{name}")
    objects[pid] = {
        "isa": "PBXFrameworksBuildPhase",
        "buildActionMask": "2147483647",
        "files": [],
        "runOnlyForDeploymentPostprocessing": "0",
    }
    return pid

def copy_files_phase(name):
    """Widget 嵌入到主 App 的 PlugIns 目录"""
    pid = uid(f"phase-embed-{name}")
    # 为 Widget 产物创建 build file
    bfid = uid(f"buildfile-embed-{widget_product_ref}-{name}")
    objects[bfid] = {
        "isa": "PBXBuildFile",
        "fileRef": widget_product_ref,
        "settings": {"ATTRIBUTES": ["RemoveHeadersOnCopy"]},
    }
    objects[pid] = {
        "isa": "PBXCopyFilesBuildPhase",
        "buildActionMask": "2147483647",
        "dstPath": "",
        "dstSubfolderSpec": "13",  # PlugIns
        "files": [bfid],
        "runOnlyForDeploymentPostprocessing": "0",
        "name": "Embed Foundation Extensions",
    }
    return pid

app_sources_phase = sources_phase(app_file_refs + shared_file_refs + app_shared_file_refs, "app")
widget_sources_phase = sources_phase(widget_file_refs + shared_file_refs, "widget")
# 与 Windows 版共用一份插图，随应用离线分发。
summit = add(uid("summit-art"), isa="PBXFileReference", lastKnownFileType="image.png",
             name="Summit.png", path="windows/assets/Summit.png", sourceTree="SOURCE_ROOT")
objects[main_group]["children"].append(summit)
landscapes = add(uid("landscapes"), isa="PBXFileReference", lastKnownFileType="folder",
                 name="Landscapes", path="windows/assets/Landscapes", sourceTree="SOURCE_ROOT")
objects[main_group]["children"].append(landscapes)
baseline = add(uid("baseline"), isa="PBXFileReference", lastKnownFileType="text.json",
               name="baseline.json", path="windows/assets/baseline.json", sourceTree="SOURCE_ROOT")
journals = add(uid("journals"), isa="PBXFileReference", lastKnownFileType="text.json",
               name="journals.json", path="windows/assets/journals.json", sourceTree="SOURCE_ROOT")
domestic = add(uid("domestic-journals"), isa="PBXFileReference", lastKnownFileType="text.json",
               name="domestic-journals.json", path="windows/assets/domestic-journals.json", sourceTree="SOURCE_ROOT")
issues = add(uid("issues"), isa="PBXFileReference", lastKnownFileType="text.json",
             name="issues.json", path="windows/assets/issues.json", sourceTree="SOURCE_ROOT")
journal_links = add(uid("journal-links"), isa="PBXFileReference", lastKnownFileType="text.json",
                    name="journal-links.json", path="windows/assets/journal-links.json", sourceTree="SOURCE_ROOT")
icon = add(uid("app-icon"), isa="PBXFileReference", lastKnownFileType="image.icns",
           name="AppIcon.icns", path="assets/AppIcon.icns", sourceTree="SOURCE_ROOT")
objects[main_group]["children"].extend([baseline, journals, domestic, issues, journal_links, icon])
app_resources_phase = resources_phase("app", [summit, landscapes, baseline, journals, domestic, issues, journal_links, icon])
widget_resources_phase = resources_phase("widget", [landscapes])
app_frameworks_phase = frameworks_phase("app")
widget_frameworks_phase = frameworks_phase("widget")
app_embed_phase = copy_files_phase("app")

# ============ Build Configurations ============

def build_config(scope, name, settings):
    """scope 用于生成唯一 uid（project/app/widget）"""
    cid = uid(f"buildconfig-{scope}-{name}")
    objects[cid] = {
        "isa": "XCBuildConfiguration",
        "buildSettings": settings,
        "name": name,
    }
    return cid

def config_list(target_name, debug_cfg, release_cfg):
    lid = uid(f"configlist-{target_name}")
    objects[lid] = {
        "isa": "XCConfigurationList",
        "buildConfigurations": [debug_cfg, release_cfg],
        "defaultConfigurationIsVisible": "0",
        "defaultConfigurationName": "Release",
    }
    return lid

# 项目级 Debug 配置
project_debug_settings = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "CODE_SIGN_IDENTITY": "-",
    "CODE_SIGN_STYLE": "Manual",
    "DEBUG_INFORMATION_FORMAT": "dwarf",
    "ENABLE_TESTABILITY": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "GCC_OPTIMIZATION_LEVEL": "0",
    "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
    "MACOSX_DEPLOYMENT_TARGET": "13.0",
    "ONLY_ACTIVE_ARCH": "YES",
    "SDKROOT": "macosx",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
    "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
    "SWIFT_VERSION": "5.0",
}

project_release_settings = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "CODE_SIGN_IDENTITY": "-",
    "CODE_SIGN_STYLE": "Manual",
    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
    "ENABLE_NS_ASSERTIONS": "NO",
    "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "MACOSX_DEPLOYMENT_TARGET": "13.0",
    "SDKROOT": "macosx",
    "SWIFT_COMPILATION_MODE": "wholemodule",
    "SWIFT_OPTIMIZATION_LEVEL": "-O",
    "SWIFT_VERSION": "5.0",
}

project_debug_cfg = build_config("project", "Debug", project_debug_settings)
project_release_cfg = build_config("project", "Release", project_release_settings)
project_config_list = config_list("project", project_debug_cfg, project_release_cfg)

# 主 App target 配置
app_debug_settings = {
    "CODE_SIGN_ENTITLEMENTS": "CCFDDLReminder/CCFDDLReminder.entitlements",
    "CODE_SIGN_IDENTITY": "-",
    "CODE_SIGN_STYLE": "Manual",
    "COMBINE_HIDPI_IMAGES": "YES",
    "INFOPLIST_FILE": "CCFDDLReminder/Info.plist",
    "MACOSX_DEPLOYMENT_TARGET": "14.0",
    "PRODUCT_BUNDLE_IDENTIFIER": "com.ccfddl.reminder",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"],
    "SWIFT_VERSION": "5.0",
    "ENABLE_HARDENED_RUNTIME": "NO",
    "ENABLE_APP_SANDBOX": "NO",
}
app_release_settings = dict(app_debug_settings)
app_debug_cfg = build_config("app", "Debug", app_debug_settings)
app_release_cfg = build_config("app", "Release", app_release_settings)
app_config_list = config_list("app", app_debug_cfg, app_release_cfg)

# Widget target 配置
widget_debug_settings = {
    "CODE_SIGN_ENTITLEMENTS": "CCFDDLWidget/CCFDDLWidget.entitlements",
    "CODE_SIGN_IDENTITY": "-",
    "CODE_SIGN_STYLE": "Manual",
    "COMBINE_HIDPI_IMAGES": "YES",
    "INFOPLIST_FILE": "CCFDDLWidget/Info.plist",
    "MACOSX_DEPLOYMENT_TARGET": "14.0",
    "PRODUCT_BUNDLE_IDENTIFIER": "com.ccfddl.reminder.widget",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks", "@executable_path/../../../../Frameworks"],
    "SKIP_INSTALL": "YES",
    "SWIFT_VERSION": "5.0",
    "ENABLE_HARDENED_RUNTIME": "NO",
    "ENABLE_APP_SANDBOX": "YES",
}
widget_release_settings = dict(widget_debug_settings)
widget_debug_cfg = build_config("widget", "Debug", widget_debug_settings)
widget_release_cfg = build_config("widget", "Release", widget_release_settings)
widget_config_list = config_list("widget", widget_debug_cfg, widget_release_cfg)

# ============ Targets ============

def native_target(name, product_ref, config_list, phases, dependencies=[]):
    tid = uid(f"target-{name}")
    objects[tid] = {
        "isa": "PBXNativeTarget",
        "buildConfigurationList": config_list,
        "buildPhases": phases,
        "buildRules": [],
        "dependencies": dependencies,
        "name": name,
        "productName": name,
        "productReference": product_ref,
        "productType": "com.apple.product-type.application" if name == "CCFDDLReminder" else "com.apple.product-type.app-extension",
    }
    return tid

# Widget target
widget_target = native_target(
    "CCFDDLWidget", widget_product_ref, widget_config_list,
    [widget_sources_phase, widget_frameworks_phase, widget_resources_phase],
)

# Widget 依赖（target dependency + container proxy）
widget_dep_id = uid(f"dependency-widget")
objects[widget_dep_id] = {
    "isa": "PBXTargetDependency",
    "target": widget_target,
    "targetProxy": None,  # 后面补
}
# 主 App 依赖 widget target
app_dep_id = uid(f"dependency-app-on-widget")
objects[app_dep_id] = {
    "isa": "PBXTargetDependency",
    "target": widget_target,
}

# 主 App target（依赖 Widget，以便嵌入）
app_target = native_target(
    "CCFDDLReminder", app_product_ref, app_config_list,
    [app_sources_phase, app_frameworks_phase, app_resources_phase, app_embed_phase],
    dependencies=[app_dep_id],
)

# 为 target dependency 创建 container item proxy
container_proxy_id = uid(f"containerproxy-widget")
objects[container_proxy_id] = {
    "isa": "PBXContainerItemProxy",
    "containerPortal": uid("project-root"),  # 后面补
    "proxyType": "1",
    "remoteGlobalIDString": widget_target,
    "remoteInfo": "CCFDDLWidget",
}
objects[app_dep_id]["targetProxy"] = container_proxy_id

# ============ Project 对象 ============
project_id = uid("project-root")
objects[project_id] = {
    "isa": "PBXProject",
    "attributes": {
        "BuildIndependentTargetsInParallel": "1",
        "LastSwiftUpdateCheck": "1500",
        "LastUpgradeCheck": "1500",
        "TargetAttributes": {
            app_target: {"CreatedOnToolsVersion": "15.0"},
            widget_target: {"CreatedOnToolsVersion": "15.0"},
        },
    },
    "buildConfigurationList": project_config_list,
    "compatibilityVersion": "Xcode 14.0",
    "developmentRegion": "zh-Hans",
    "hasScannedForEncodings": "0",
    "knownRegions": ["en", "Base", "zh-Hans"],
    "mainGroup": main_group,
    "productRefGroup": products_group,
    "projectDirPath": "",
    "projectRoot": "",
    "targets": [app_target, widget_target],
}

# ============ 生成 pbxproj 文本 ============

def quote(s):
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"') + '"'

def render_value(v, indent):
    """渲染一个值为 pbxproj 格式的字符串（不含行尾换行）"""
    if isinstance(v, list):
        if not v:
            return "()"
        items = ", ".join(render_value(x, indent) for x in v)
        return "(" + items + ")"
    if isinstance(v, dict):
        parts = []
        for k, val in v.items():
            parts.append(f"{k} = {render_value(val, indent)};")
        return "{ " + " ".join(parts) + " }"
    if isinstance(v, bool):
        return "YES" if v else "NO"
    if isinstance(v, (int, float)):
        return str(v)
    return quote(v)

lines = []
lines.append("// !$*UTF8*$!")
lines.append("{")
lines.append("\tarchiveVersion = 1;")
lines.append("\tclasses = {")
lines.append("\t};")
lines.append("\tobjectVersion = 56;")
lines.append("\tobjects = {")

# 输出所有对象
for oid in sorted(objects.keys()):
    obj = objects[oid]
    isa = obj.pop("isa")
    lines.append(f"\n/* Begin {isa} section */")
    lines.append(f"\t{oid} /* {isa} */ = {{")
    lines.append(f"\t\tisa = {isa};")
    for k, v in obj.items():
        lines.append(f"\t\t{k} = {render_value(v, 2)};")
    lines.append("\t};")
    lines.append(f"/* End {isa} section */")
    obj["isa"] = isa

lines.append("\n\t};")
lines.append(f"\trootObject = {project_id} /* Project object */;")
lines.append("}")

output = "\n".join(lines) + "\n"

pbxproj_path = os.path.join(PROJECT_DIR, "CCFDDLReminder.xcodeproj")
os.makedirs(pbxproj_path, exist_ok=True)
with open(os.path.join(pbxproj_path, "project.pbxproj"), "w") as f:
    f.write(output)

print(f"已生成 {pbxproj_path}/project.pbxproj")
print(f"主 App target: {app_target}")
print(f"Widget target: {widget_target}")
