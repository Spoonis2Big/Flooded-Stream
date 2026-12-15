#!/usr/bin/env python3
"""Writes FloodedStream.xcodeproj from the files under FloodedStream/.

Run it again after adding or removing a Swift file:  python3 tools/make_xcodeproj.py
(Xcode can also add files itself; this script just keeps the project reproducible without a Mac.)
"""
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = "FloodedStream"
BUNDLE_ID = "app.floodedstream"  # placeholder: change to one based on a domain you own before the first upload
DEPLOYMENT = "17.0"


def uid(*parts):
    return hashlib.md5("/".join(parts).encode()).hexdigest()[:24].upper()


def q(s):
    if s and all(c.isalnum() or c in "._/$" for c in s):
        return s
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


# --- collect files ---------------------------------------------------------
groups = {}  # folder -> [file]
for folder in sorted(os.listdir(os.path.join(ROOT, APP))):
    full = os.path.join(ROOT, APP, folder)
    if not os.path.isdir(full):
        continue
    entries = []
    for name in sorted(os.listdir(full)):
        if name.endswith(".swift") or name.endswith(".xcassets") or name == "Info.plist":
            entries.append(name)
    groups[folder] = entries

objects = {}


def add(oid, isa, **fields):
    objects[oid] = (isa, fields)


main_group = uid("group", "main")
app_group = uid("group", APP)
products_group = uid("group", "Products")
frameworks_group = uid("group", "Frameworks")
app_product = uid("product", APP)
target = uid("target", APP)
project = uid("project")
sources_phase = uid("phase", "sources")
resources_phase = uid("phase", "resources")
frameworks_phase = uid("phase", "frameworks")
package_ref = uid("package", "Core")
package_dep = uid("packagedep", "FloodedCore")
package_build = uid("build", "FloodedCore")
core_ref = uid("file", "Core")

source_builds, resource_builds, folder_groups = [], [], []
for folder, files in groups.items():
    gid = uid("group", APP, folder)
    children = []
    for name in files:
        fid = uid("file", folder, name)
        children.append(fid)
        if name.endswith(".swift"):
            add(fid, "PBXFileReference", lastKnownFileType="sourcecode.swift", path=name, sourceTree='"<group>"')
            bid = uid("build", folder, name)
            add(bid, "PBXBuildFile", fileRef=fid)
            source_builds.append(bid)
        elif name.endswith(".xcassets"):
            add(fid, "PBXFileReference", lastKnownFileType="folder.assetcatalog", path=name, sourceTree='"<group>"')
            bid = uid("build", folder, name)
            add(bid, "PBXBuildFile", fileRef=fid)
            resource_builds.append(bid)
        else:  # Info.plist: referenced by the build settings, not copied
            add(fid, "PBXFileReference", lastKnownFileType="text.plist.xml", path=name, sourceTree='"<group>"')
    add(gid, "PBXGroup", children=children, path=folder, sourceTree='"<group>"')
    folder_groups.append(gid)

add(core_ref, "PBXFileReference", lastKnownFileType="wrapper", path="Core", sourceTree='"<group>"')
add(app_group, "PBXGroup", children=folder_groups, path=APP, sourceTree='"<group>"')
add(app_product, "PBXFileReference", explicitFileType="wrapper.application", includeInIndex="0", path=APP + ".app", sourceTree="BUILT_PRODUCTS_DIR")
add(products_group, "PBXGroup", children=[app_product], name="Products", sourceTree='"<group>"')
add(frameworks_group, "PBXGroup", children=[], name="Frameworks", sourceTree='"<group>"')
add(main_group, "PBXGroup", children=[core_ref, app_group, frameworks_group, products_group], sourceTree='"<group>"')

add(sources_phase, "PBXSourcesBuildPhase", buildActionMask="2147483647", files=source_builds, runOnlyForDeploymentPostprocessing="0")
add(resources_phase, "PBXResourcesBuildPhase", buildActionMask="2147483647", files=resource_builds, runOnlyForDeploymentPostprocessing="0")
add(package_build, "PBXBuildFile", productRef=package_dep)
add(frameworks_phase, "PBXFrameworksBuildPhase", buildActionMask="2147483647", files=[package_build], runOnlyForDeploymentPostprocessing="0")

add(package_ref, "XCLocalSwiftPackageReference", relativePath="Core")
add(package_dep, "XCSwiftPackageProductDependency", package=package_ref, productName="FloodedCore")

common_project = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "GCC_NO_COMMON_BLOCKS": "YES",
    "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT,
    "SDKROOT": "iphoneos",
    "SWIFT_VERSION": "5.0",
    "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
}
debug_project = dict(common_project, **{
    "DEBUG_INFORMATION_FORMAT": "dwarf",
    "ENABLE_TESTABILITY": "YES",
    "GCC_OPTIMIZATION_LEVEL": "0",
    "ONLY_ACTIVE_ARCH": "YES",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": '"DEBUG $(inherited)"',
    "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"',
})
release_project = dict(common_project, **{
    "DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"',
    "SWIFT_COMPILATION_MODE": "wholemodule",
    "VALIDATE_PRODUCT": "YES",
})
target_settings = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1",
    "DEVELOPMENT_TEAM": '""',
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "NO",
    "INFOPLIST_FILE": APP + "/Resources/Info.plist",
    "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/Frameworks"',
    "MARKETING_VERSION": "0.2.0",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
    "PRODUCT_NAME": '"$(TARGET_NAME)"',
    "SUPPORTED_PLATFORMS": '"iphoneos iphonesimulator"',
    "SUPPORTS_MACCATALYST": "NO",
    "TARGETED_DEVICE_FAMILY": '"1,2"',
}

configs = {}
for level, (dbg, rel) in {"project": (debug_project, release_project), "target": (target_settings, target_settings)}.items():
    ids = []
    for name, settings in (("Debug", dbg), ("Release", rel)):
        cid = uid("config", level, name)
        add(cid, "XCBuildConfiguration", buildSettings=settings, name=name)
        ids.append(cid)
    lid = uid("configlist", level)
    add(lid, "XCConfigurationList", buildConfigurations=ids, defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
    configs[level] = lid

add(target, "PBXNativeTarget", buildConfigurationList=configs["target"], buildPhases=[sources_phase, frameworks_phase, resources_phase],
    buildRules=[], dependencies=[], name=APP, packageProductDependencies=[package_dep], productName=APP,
    productReference=app_product, productType='"com.apple.product-type.application"')

add(project, "PBXProject", attributes={"BuildIndependentTargetsInParallel": "1", "LastSwiftUpdateCheck": "1600", "LastUpgradeCheck": "1600",
                                       "TargetAttributes": {target: {"CreatedOnToolsVersion": "16.0"}}},
    buildConfigurationList=configs["project"], compatibilityVersion='"Xcode 14.0"', developmentRegion="en", hasScannedForEncodings="0",
    knownRegions=["en", "Base"], mainGroup=main_group, packageReferences=[package_ref], productRefGroup=products_group,
    projectDirPath='""', projectRoot='""', targets=[target])


# --- write -----------------------------------------------------------------
def fmt(value, indent):
    pad = "\t" * indent
    if isinstance(value, dict):
        lines = ["{"]
        for k in sorted(value):
            lines.append(f"{pad}\t{q(k) if not k.startswith(chr(34)) else k} = {fmt(value[k], indent + 1)};")
        lines.append(pad + "}")
        return "\n".join(lines)
    if isinstance(value, list):
        if not value:
            return "(\n" + pad + ")"
        return "(\n" + "".join(f"{pad}\t{fmt(v, indent + 1)},\n" for v in value) + pad + ")"
    return value if value.startswith('"') else q(value)


out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 60;", "\tobjects = {"]
by_isa = {}
for oid, (isa, fields) in objects.items():
    by_isa.setdefault(isa, []).append((oid, fields))
for isa in sorted(by_isa):
    out.append(f"\n/* Begin {isa} section */")
    for oid, fields in sorted(by_isa[isa]):
        body = dict(fields)
        body["isa"] = isa
        out.append(f"\t\t{oid} = {fmt(body, 2)};")
    out.append(f"/* End {isa} section */")
out += ["\t};", f"\trootObject = {project};", "}", ""]

proj_dir = os.path.join(ROOT, APP + ".xcodeproj")
os.makedirs(proj_dir, exist_ok=True)
with open(os.path.join(proj_dir, "project.pbxproj"), "w") as f:
    f.write("\n".join(out))
scheme_dir = os.path.join(proj_dir, "xcshareddata", "xcschemes")
os.makedirs(scheme_dir, exist_ok=True)
ref = f'''<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target}" BuildableName = "{APP}.app" BlueprintName = "{APP}" ReferencedContainer = "container:{APP}.xcodeproj"></BuildableReference>'''
with open(os.path.join(scheme_dir, APP + ".xcscheme"), "w") as f:
    f.write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {ref}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
''')
print("wrote", os.path.relpath(proj_dir, ROOT), "with", len(source_builds), "Swift files")
