#!/usr/bin/env python3
"""Deterministic Xcode project; no third-party project generator required."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
def identifier(value): return hashlib.sha1(value.encode()).hexdigest()[:24].upper()
def plist(value, depth=0):
    if isinstance(value, dict):
        return "{\n" + "".join("\t" * (depth + 1) + json.dumps(k) + " = " + plist(v, depth+1) + ";\n" for k, v in value.items()) + "\t"*depth + "}"
    if isinstance(value, list): return "(" + ", ".join(plist(v, depth+1) for v in value) + ")"
    return json.dumps(str(value))

def generate():
    objects = {}
    def add(key, isa, **values):
        key = identifier(key); objects[key] = {"isa": isa, **values}; return key
    files = {}
    for path in sorted([*ROOT.glob("Core/*.swift"), *ROOT.glob("WisperNote/**/*.swift")]):
        relative = path.relative_to(ROOT).as_posix()
        files[relative] = add(relative, "PBXFileReference", lastKnownFileType="sourcecode.swift", path=relative, sourceTree="<group>")
    for path, kind in [("Config/Shared.xcconfig", "text.xcconfig"), ("WisperNote/Resources/Models", "folder"),
                       ("WisperNote/Resources/Licenses", "folder"), ("WisperNote/Resources/PrivacyInfo.xcprivacy", "text.xml"),
                       ("WisperNote/Resources/Assets.xcassets", "folder.assetcatalog"),
                       ("Libraries/WNSpeech.framework", "wrapper.framework"), ("Libraries/WNTranslation.framework", "wrapper.framework")]:
        files[path] = add(path, "PBXFileReference", lastKnownFileType=kind, path=path, sourceTree="<group>")
    product = add("product", "PBXFileReference", explicitFileType="wrapper.application", path="wisper-note.app", sourceTree="BUILT_PRODUCTS_DIR")
    products = add("products", "PBXGroup", children=[product], name="Products", sourceTree="<group>")
    main = add("main", "PBXGroup", children=list(files.values())+[products], sourceTree="<group>")
    def member(key, reference, **settings):
        return add(key, "PBXBuildFile", fileRef=reference, **({"settings": settings} if settings else {}))
    def phase(key, isa, members, **values):
        return add(key, isa, buildActionMask="2147483647", files=members, runOnlyForDeploymentPostprocessing="0", **values)
    sources = phase("sources", "PBXSourcesBuildPhase", [member("source:"+p, r) for p, r in files.items() if p.endswith(".swift")])
    resources = phase("resources", "PBXResourcesBuildPhase", [member("resource:"+p, r) for p, r in files.items() if p.startswith("WisperNote/Resources/")])
    frameworks = [r for p, r in files.items() if p.endswith(".framework")]
    links = phase("links", "PBXFrameworksBuildPhase", [member("link:"+r, r) for r in frameworks])
    embeds = phase("embeds", "PBXCopyFilesBuildPhase", [member("embed:"+r, r, ATTRIBUTES=["CodeSignOnCopy", "RemoveHeadersOnCopy"]) for r in frameworks], dstPath="", dstSubfolderSpec="10", name="Embed Frameworks")
    verify = phase("verify", "PBXShellScriptBuildPhase", [], name="Verify offline model identities", shellPath="/bin/bash",
                   shellScript='set -euo pipefail\ncd "$PROJECT_DIR"\npython3 scripts/models.py verify\n', alwaysOutOfDate="1", inputPaths=[], outputPaths=[])
    def configs(key, settings):
        members = []
        for name in ("Debug", "Release"):
            members.append(add(key+name, "XCBuildConfiguration", name=name, baseConfigurationReference=files["Config/Shared.xcconfig"], buildSettings={**settings, "SWIFT_OPTIMIZATION_LEVEL": "-Onone" if name=="Debug" else "-O", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG" if name=="Debug" else "", "ENABLE_HARDENED_RUNTIME": "NO" if name=="Debug" else "YES"}))
        return add(key+"configs", "XCConfigurationList", buildConfigurations=members, defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
    project_configs = configs("project", {"SDKROOT": "macosx", "SUPPORTED_PLATFORMS": "macosx", "CLANG_CXX_LANGUAGE_STANDARD": "c++17", "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym"})
    app_configs = configs("app", {
        "PRODUCT_NAME": "wisper-note", "PRODUCT_MODULE_NAME": "WisperNote", "PRODUCT_BUNDLE_IDENTIFIER": "com.amornj.wisper-note",
        "INFOPLIST_FILE": "WisperNote/Info.plist", "CODE_SIGN_ENTITLEMENTS": "WisperNote/WisperNote.entitlements",
        "SWIFT_OBJC_BRIDGING_HEADER": "WisperNote/BridgingHeader.h",
        "HEADER_SEARCH_PATHS": ["$(inherited)", "$(PROJECT_DIR)/Native/Speech", "$(PROJECT_DIR)/Native/Translation"],
        "FRAMEWORK_SEARCH_PATHS": ["$(inherited)", "$(PROJECT_DIR)/Libraries"],
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"],
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ENABLE_PREVIEWS": "YES", "COMBINE_HIDPI_IMAGES": "YES"})
    target = add("app-target", "PBXNativeTarget", buildConfigurationList=app_configs, buildPhases=[verify, sources, links, resources, embeds], buildRules=[], dependencies=[], name="WisperNote", productName="wisper-note", productReference=product, productType="com.apple.product-type.application")
    project = add("project", "PBXProject", attributes={"LastUpgradeCheck": "1600"}, buildConfigurationList=project_configs, compatibilityVersion="Xcode 14.0", developmentRegion="en", knownRegions=["en", "th", "Base"], mainGroup=main, productRefGroup=products, projectDirPath="", projectRoot="", targets=[target])
    directory = ROOT / "WisperNote.xcodeproj"
    directory.mkdir(exist_ok=True)
    (directory / "project.pbxproj").write_text("// !$*UTF8*$!\n"+plist({"archiveVersion": "1", "classes": {}, "objectVersion": "56", "objects": objects, "rootObject": project})+"\n")
    schemes = directory / "xcshareddata/xcschemes"; schemes.mkdir(parents=True, exist_ok=True)
    ref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="wisper-note.app" BlueprintName="WisperNote" ReferencedContainer="container:WisperNote.xcodeproj"/>'
    (schemes/"WisperNote.xcscheme").write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug"/>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>\n''')
    print("Generated WisperNote.xcodeproj")
if __name__ == "__main__": generate()
