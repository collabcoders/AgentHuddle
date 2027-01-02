#!/usr/bin/env python3
"""Regenerate `Agent Huddle.xcodeproj/project.pbxproj` from the folders on disk.

Run it from the repo root after adding, removing or moving a source file:

    python3 Tools/gen_xcodeproj.py

Rules it implements (so nobody edits the pbxproj by hand):
- every `.swift` under `Agent Huddle/` is compiled into the app target;
- every `.swift` under `Agent HuddleTests/` is compiled into the unit-test target;
- every folder listed in RESOURCE_FOLDERS is copied into the app bundle as a folder reference;
- object IDs are derived from the path, so the output is stable and diff-friendly.
The script only needs Python 3 (no Xcode), and checks its own output for dangling IDs.

Copied from `/opt/data/projects/playlist/PlaylistDJTools/Tools/gen_xcodeproj.py` (same repo
shape, xcode-project-from-linux skill) with the constants below changed for Agent Huddle.
"""
import collections
import hashlib
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = "Agent Huddle"
TESTS = "Agent HuddleTests"
MODULE = "Agent_Huddle"
BUNDLE_ID = "com.collabcoders.AgentHuddle"
TEAM = "599267FNH5"
DEPLOYMENT_TARGET = "14.0"
MARKETING_VERSION = "0.2.1"
# Folders (relative to the app folder) that ship inside the app bundle as-is. An entry ending in
# `.xcassets` becomes a single `folder.assetcatalog` file reference instead of a plain `folder`.
RESOURCE_FOLDERS = ["Assets.xcassets"]

PROJECT, MAIN_GROUP, PRODUCTS_GROUP = "AA0000000000000000000001", "AA0000000000000000000002", "AA0000000000000000000003"
APP_PRODUCT, TEST_PRODUCT = "AB0000000000000000000001", "AB0000000000000000000002"
APP_SOURCES, APP_FRAMEWORKS, APP_RESOURCES = "AC0000000000000000000001", "AC0000000000000000000002", "AC0000000000000000000003"
TEST_SOURCES, TEST_FRAMEWORKS, TEST_RESOURCES = "AC0000000000000000000004", "AC0000000000000000000005", "AC0000000000000000000006"
APP_TARGET, TEST_TARGET = "AD0000000000000000000001", "AD0000000000000000000002"
PROJECT_CONFIGS, APP_CONFIGS, TEST_CONFIGS = "AE0000000000000000000001", "AE0000000000000000000002", "AE0000000000000000000003"
CFG = ["AF000000000000000000000%d" % i for i in range(1, 7)]
TARGET_DEP, CONTAINER_PROXY = "B00000000000000000000001", "B00000000000000000000002"


def oid(kind, path):
    """24 uppercase hex chars: 2-char kind prefix + 22 chars of the path hash."""
    return kind + hashlib.md5(path.encode("utf-8")).hexdigest()[:22].upper()


def q(name):
    """Quote a pbxproj value when it is not a plain identifier."""
    return name if re.fullmatch(r"[A-Za-z0-9_./]+", name) else '"' + name.replace('"', '\\"') + '"'


def walk(top):
    """-> (dirs, swift_files) as paths relative to the repo root, sorted, skipping resource folders."""
    dirs, files = [], []
    skip = {os.path.join(APP, r) for r in RESOURCE_FOLDERS}
    for cur, subdirs, names in os.walk(os.path.join(ROOT, top)):
        rel = os.path.relpath(cur, ROOT)
        if rel in skip:
            subdirs[:] = []
            continue
        subdirs[:] = sorted(
            d for d in subdirs
            if not d.startswith(".") and not d.endswith(".xcassets") and os.path.join(rel, d) not in skip
        )
        dirs.append(rel)
        for n in sorted(names):
            if n.endswith(".swift"):
                files.append(os.path.join(rel, n))
    return dirs, files


def main():
    app_dirs, app_files = walk(APP)
    test_dirs, test_files = walk(TESTS)
    resources = [os.path.join(APP, r) for r in RESOURCE_FOLDERS if os.path.isdir(os.path.join(ROOT, APP, r))]
    if not app_files:
        sys.exit("no Swift files found under '%s'" % APP)

    out = []
    w = out.append
    w("// !$*UTF8*$!")
    w("{")
    w("\tarchiveVersion = 1;")
    w("\tclasses = {")
    w("\t};")
    w("\tobjectVersion = 56;")
    w("\tobjects = {")
    w("")

    w("/* Begin PBXBuildFile section */")
    for f in app_files + test_files:
        n = os.path.basename(f)
        w("\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };" % (oid("B1", f), n, oid("F1", f), n))
    for r in resources:
        n = os.path.basename(r)
        w("\t\t%s /* %s in Resources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };" % (oid("B2", r), n, oid("F2", r), n))
    w("/* End PBXBuildFile section */")
    w("")

    w("/* Begin PBXContainerItemProxy section */")
    w("\t\t%s /* PBXContainerItemProxy */ = {" % CONTAINER_PROXY)
    w("\t\t\tisa = PBXContainerItemProxy;")
    w("\t\t\tcontainerPortal = %s /* Project object */;" % PROJECT)
    w("\t\t\tproxyType = 1;")
    w("\t\t\tremoteGlobalIDString = %s;" % APP_TARGET)
    w("\t\t\tremoteInfo = %s;" % q(APP))
    w("\t\t};")
    w("/* End PBXContainerItemProxy section */")
    w("")

    w("/* Begin PBXFileReference section */")
    w("\t\t%s /* %s.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = %s; sourceTree = BUILT_PRODUCTS_DIR; };" % (APP_PRODUCT, APP, q(APP + ".app")))
    w("\t\t%s /* %s.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = %s; sourceTree = BUILT_PRODUCTS_DIR; };" % (TEST_PRODUCT, TESTS, q(TESTS + ".xctest")))
    for f in app_files + test_files:
        n = os.path.basename(f)
        w("\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = %s; sourceTree = \"<group>\"; };" % (oid("F1", f), n, q(n)))
    for r in resources:
        n = os.path.basename(r)
        file_type = "folder.assetcatalog" if n.endswith(".xcassets") else "folder"
        w("\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; };" % (oid("F2", r), n, file_type, q(n)))
    w("/* End PBXFileReference section */")
    w("")

    w("/* Begin PBXFrameworksBuildPhase section */")
    for pid in (APP_FRAMEWORKS, TEST_FRAMEWORKS):
        w("\t\t%s /* Frameworks */ = {" % pid)
        w("\t\t\tisa = PBXFrameworksBuildPhase;")
        w("\t\t\tbuildActionMask = 2147483647;")
        w("\t\t\tfiles = (")
        w("\t\t\t);")
        w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        w("\t\t};")
    w("/* End PBXFrameworksBuildPhase section */")
    w("")

    w("/* Begin PBXGroup section */")
    w("\t\t%s = {" % MAIN_GROUP)
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w("\t\t\t\t%s /* %s */," % (oid("61", APP), APP))
    w("\t\t\t\t%s /* %s */," % (oid("61", TESTS), TESTS))
    w("\t\t\t\t%s /* Products */," % PRODUCTS_GROUP)
    w("\t\t\t);")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w("\t\t%s /* Products */ = {" % PRODUCTS_GROUP)
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w("\t\t\t\t%s /* %s.app */," % (APP_PRODUCT, APP))
    w("\t\t\t\t%s /* %s.xctest */," % (TEST_PRODUCT, TESTS))
    w("\t\t\t);")
    w("\t\t\tname = Products;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    all_files = app_files + test_files
    for d in app_dirs + test_dirs:
        name = os.path.basename(d)
        subdirs = sorted(x for x in app_dirs + test_dirs if os.path.dirname(x) == d)
        files = sorted(f for f in all_files if os.path.dirname(f) == d)
        res = sorted(r for r in resources if os.path.dirname(r) == d)
        w("\t\t%s /* %s */ = {" % (oid("61", d), name))
        w("\t\t\tisa = PBXGroup;")
        w("\t\t\tchildren = (")
        for f in files:
            w("\t\t\t\t%s /* %s */," % (oid("F1", f), os.path.basename(f)))
        for r in res:
            w("\t\t\t\t%s /* %s */," % (oid("F2", r), os.path.basename(r)))
        for s in subdirs:
            w("\t\t\t\t%s /* %s */," % (oid("61", s), os.path.basename(s)))
        w("\t\t\t);")
        w("\t\t\tpath = %s;" % q(name))
        w("\t\t\tsourceTree = \"<group>\";")
        w("\t\t};")
    w("/* End PBXGroup section */")
    w("")

    w("/* Begin PBXNativeTarget section */")
    for tid, cfgs, phases, deps, name, product, ptype, pname in (
        (APP_TARGET, APP_CONFIGS, (APP_SOURCES, APP_FRAMEWORKS, APP_RESOURCES), None, APP, APP_PRODUCT, "com.apple.product-type.application", APP + ".app"),
        (TEST_TARGET, TEST_CONFIGS, (TEST_SOURCES, TEST_FRAMEWORKS, TEST_RESOURCES), TARGET_DEP, TESTS, TEST_PRODUCT, "com.apple.product-type.bundle.unit-test", TESTS + ".xctest"),
    ):
        w("\t\t%s /* %s */ = {" % (tid, name))
        w("\t\t\tisa = PBXNativeTarget;")
        w("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget \"%s\" */;" % (cfgs, name))
        w("\t\t\tbuildPhases = (")
        w("\t\t\t\t%s /* Sources */," % phases[0])
        w("\t\t\t\t%s /* Frameworks */," % phases[1])
        w("\t\t\t\t%s /* Resources */," % phases[2])
        w("\t\t\t);")
        w("\t\t\tbuildRules = (")
        w("\t\t\t);")
        w("\t\t\tdependencies = (")
        if deps:
            w("\t\t\t\t%s /* PBXTargetDependency */," % deps)
        w("\t\t\t);")
        w("\t\t\tname = %s;" % q(name))
        w("\t\t\tproductName = %s;" % q(name))
        w("\t\t\tproductReference = %s /* %s */;" % (product, pname))
        w("\t\t\tproductType = \"%s\";" % ptype)
        w("\t\t};")
    w("/* End PBXNativeTarget section */")
    w("")

    w("/* Begin PBXProject section */")
    w("\t\t%s /* Project object */ = {" % PROJECT)
    w("\t\t\tisa = PBXProject;")
    w("\t\t\tattributes = {")
    w("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    w("\t\t\t\tLastSwiftUpdateCheck = 1600;")
    w("\t\t\t\tLastUpgradeCheck = 1600;")
    w("\t\t\t\tTargetAttributes = {")
    w("\t\t\t\t\t%s = {" % APP_TARGET)
    w("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
    w("\t\t\t\t\t};")
    w("\t\t\t\t\t%s = {" % TEST_TARGET)
    w("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
    w("\t\t\t\t\t\tTestTargetID = %s;" % APP_TARGET)
    w("\t\t\t\t\t};")
    w("\t\t\t\t};")
    w("\t\t\t};")
    w("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXProject \"%s\" */;" % (PROJECT_CONFIGS, APP))
    w("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    w("\t\t\tdevelopmentRegion = en;")
    w("\t\t\thasScannedForEncodings = 0;")
    w("\t\t\tknownRegions = (")
    w("\t\t\t\ten,")
    w("\t\t\t\tBase,")
    w("\t\t\t);")
    w("\t\t\tmainGroup = %s;" % MAIN_GROUP)
    w("\t\t\tproductRefGroup = %s /* Products */;" % PRODUCTS_GROUP)
    w("\t\t\tprojectDirPath = \"\";")
    w("\t\t\tprojectRoot = \"\";")
    w("\t\t\ttargets = (")
    w("\t\t\t\t%s /* %s */," % (APP_TARGET, APP))
    w("\t\t\t\t%s /* %s */," % (TEST_TARGET, TESTS))
    w("\t\t\t);")
    w("\t\t};")
    w("/* End PBXProject section */")
    w("")

    w("/* Begin PBXResourcesBuildPhase section */")
    w("\t\t%s /* Resources */ = {" % APP_RESOURCES)
    w("\t\t\tisa = PBXResourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for r in resources:
        w("\t\t\t\t%s /* %s in Resources */," % (oid("B2", r), os.path.basename(r)))
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("\t\t%s /* Resources */ = {" % TEST_RESOURCES)
    w("\t\t\tisa = PBXResourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXResourcesBuildPhase section */")
    w("")

    w("/* Begin PBXSourcesBuildPhase section */")
    for pid, files in ((APP_SOURCES, app_files), (TEST_SOURCES, test_files)):
        w("\t\t%s /* Sources */ = {" % pid)
        w("\t\t\tisa = PBXSourcesBuildPhase;")
        w("\t\t\tbuildActionMask = 2147483647;")
        w("\t\t\tfiles = (")
        for f in files:
            w("\t\t\t\t%s /* %s in Sources */," % (oid("B1", f), os.path.basename(f)))
        w("\t\t\t);")
        w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        w("\t\t};")
    w("/* End PBXSourcesBuildPhase section */")
    w("")

    w("/* Begin PBXTargetDependency section */")
    w("\t\t%s /* PBXTargetDependency */ = {" % TARGET_DEP)
    w("\t\t\tisa = PBXTargetDependency;")
    w("\t\t\ttarget = %s /* %s */;" % (APP_TARGET, APP))
    w("\t\t\ttargetProxy = %s /* PBXContainerItemProxy */;" % CONTAINER_PROXY)
    w("\t\t};")
    w("/* End PBXTargetDependency section */")
    w("")

    common = [
        "ALWAYS_SEARCH_USER_PATHS = NO;",
        "CLANG_ANALYZER_NONNULL = YES;",
        "CLANG_CXX_LANGUAGE_STANDARD = \"gnu++20\";",
        "CLANG_ENABLE_MODULES = YES;",
        "CLANG_ENABLE_OBJC_ARC = YES;",
        "CLANG_ENABLE_OBJC_WEAK = YES;",
        "CLANG_WARN_BOOL_CONVERSION = YES;",
        "CLANG_WARN_CONSTANT_CONVERSION = YES;",
        "CLANG_WARN_DIRECT_OBJC_ISA_USAGE = YES_ERROR;",
        "CLANG_WARN_EMPTY_BODY = YES;",
        "CLANG_WARN_ENUM_CONVERSION = YES;",
        "CLANG_WARN_INFINITE_RECURSION = YES;",
        "CLANG_WARN_INT_CONVERSION = YES;",
        "CLANG_WARN_OBJC_ROOT_CLASS = YES_ERROR;",
        "CLANG_WARN_UNGUARDED_AVAILABILITY = YES_AGGRESSIVE;",
        "CLANG_WARN_UNREACHABLE_CODE = YES;",
        "COPY_PHASE_STRIP = NO;",
        "ENABLE_STRICT_OBJC_MSGSEND = YES;",
        "ENABLE_USER_SCRIPT_SANDBOXING = NO;",
        "GCC_C_LANGUAGE_STANDARD = gnu17;",
        "GCC_NO_COMMON_BLOCKS = YES;",
        "GCC_WARN_ABOUT_RETURN_TYPE = YES_ERROR;",
        "GCC_WARN_UNINITIALIZED_AUTOS = YES_AGGRESSIVE;",
        "GCC_WARN_UNUSED_FUNCTION = YES;",
        "GCC_WARN_UNUSED_VARIABLE = YES;",
        "LOCALIZATION_PREFERS_STRING_CATALOGS = YES;",
        "MACOSX_DEPLOYMENT_TARGET = %s;" % DEPLOYMENT_TARGET,
        "SDKROOT = macosx;",
        "SWIFT_VERSION = 5.0;",
    ]
    debug_only = [
        "DEBUG_INFORMATION_FORMAT = dwarf;",
        "ENABLE_TESTABILITY = YES;",
        "GCC_DYNAMIC_NO_PIC = NO;",
        "GCC_OPTIMIZATION_LEVEL = 0;",
        "GCC_PREPROCESSOR_DEFINITIONS = (\n\t\t\t\t\t\"DEBUG=1\",\n\t\t\t\t\t\"$(inherited)\",\n\t\t\t\t);",
        "ONLY_ACTIVE_ARCH = YES;",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS = \"DEBUG $(inherited)\";",
        "SWIFT_OPTIMIZATION_LEVEL = \"-Onone\";",
    ]
    release_only = [
        "DEBUG_INFORMATION_FORMAT = \"dwarf-with-dsym\";",
        "ENABLE_NS_ASSERTIONS = NO;",
        "SWIFT_COMPILATION_MODE = wholemodule;",
    ]
    app_settings = [
        "CODE_SIGN_IDENTITY = \"-\";",
        "\"CODE_SIGN_IDENTITY[sdk=macosx*]\" = \"Apple Development\";",
        "CODE_SIGN_STYLE = Automatic;",
        "COMBINE_HIDPI_IMAGES = YES;",
        "CURRENT_PROJECT_VERSION = 1;",
        "DEVELOPMENT_TEAM = %s;" % TEAM,
        "ENABLE_APP_SANDBOX = NO;",
        "ENABLE_HARDENED_RUNTIME = YES;",
        "GENERATE_INFOPLIST_FILE = YES;",
        "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;",
        "INFOPLIST_KEY_CFBundleDisplayName = %s;" % q(APP),
        "INFOPLIST_KEY_LSApplicationCategoryType = \"public.app-category.developer-tools\";",
        "INFOPLIST_KEY_LSUIElement = YES;",
        "INFOPLIST_KEY_NSHumanReadableCopyright = \"\";",
        "LD_RUNPATH_SEARCH_PATHS = (\n\t\t\t\t\t\"$(inherited)\",\n\t\t\t\t\t\"@executable_path/../Frameworks\",\n\t\t\t\t);",
        "MARKETING_VERSION = %s;" % MARKETING_VERSION,
        "PRODUCT_BUNDLE_IDENTIFIER = %s;" % BUNDLE_ID,
        "PRODUCT_MODULE_NAME = %s;" % MODULE,
        "PRODUCT_NAME = %s;" % q(APP),
        "SWIFT_EMIT_LOC_STRINGS = YES;",
        "SWIFT_VERSION = 5.0;",
    ]
    test_settings = [
        "BUNDLE_LOADER = \"$(TEST_HOST)\";",
        "CODE_SIGN_IDENTITY = \"-\";",
        "CODE_SIGN_STYLE = Automatic;",
        "CURRENT_PROJECT_VERSION = 1;",
        "GENERATE_INFOPLIST_FILE = YES;",
        "MARKETING_VERSION = %s;" % MARKETING_VERSION,
        "PRODUCT_BUNDLE_IDENTIFIER = %s.tests;" % BUNDLE_ID,
        "PRODUCT_NAME = \"$(TARGET_NAME)\";",
        "SWIFT_EMIT_LOC_STRINGS = NO;",
        "SWIFT_VERSION = 5.0;",
        "TEST_HOST = \"$(BUILT_PRODUCTS_DIR)/%s.app/Contents/MacOS/%s\";" % (APP, APP),
    ]

    def config(cid, name, settings):
        w("\t\t%s /* %s */ = {" % (cid, name))
        w("\t\t\tisa = XCBuildConfiguration;")
        w("\t\t\tbuildSettings = {")
        for s in sorted(settings, key=lambda x: x.strip('"').lower()):
            w("\t\t\t\t" + s)
        w("\t\t\t};")
        w("\t\t\tname = %s;" % name)
        w("\t\t};")

    w("/* Begin XCBuildConfiguration section */")
    config(CFG[0], "Debug", common + debug_only)
    config(CFG[1], "Release", common + release_only)
    config(CFG[2], "Debug", app_settings)
    config(CFG[3], "Release", app_settings)
    config(CFG[4], "Debug", test_settings)
    config(CFG[5], "Release", test_settings)
    w("/* End XCBuildConfiguration section */")
    w("")

    w("/* Begin XCConfigurationList section */")
    for lid, label, a, b in (
        (PROJECT_CONFIGS, "PBXProject \"%s\"" % APP, CFG[0], CFG[1]),
        (APP_CONFIGS, "PBXNativeTarget \"%s\"" % APP, CFG[2], CFG[3]),
        (TEST_CONFIGS, "PBXNativeTarget \"%s\"" % TESTS, CFG[4], CFG[5]),
    ):
        w("\t\t%s /* Build configuration list for %s */ = {" % (lid, label))
        w("\t\t\tisa = XCConfigurationList;")
        w("\t\t\tbuildConfigurations = (")
        w("\t\t\t\t%s /* Debug */," % a)
        w("\t\t\t\t%s /* Release */," % b)
        w("\t\t\t);")
        w("\t\t\tdefaultConfigurationIsVisible = 0;")
        w("\t\t\tdefaultConfigurationName = Release;")
        w("\t\t};")
    w("/* End XCConfigurationList section */")
    w("\t};")
    w("\trootObject = %s /* Project object */;" % PROJECT)
    w("}")
    text = "\n".join(out) + "\n"

    # Self-check: every referenced ID is defined, every defined ID is referenced, names are unique per target.
    defined = set(re.findall(r"^\t\t([0-9A-F]{24})\b", text, re.M))
    counts = collections.Counter(re.findall(r"\b([0-9A-F]{24})\b", text))
    undefined = sorted(set(counts) - defined)
    orphans = sorted(d for d in defined if counts[d] < 2)
    if undefined or orphans:
        sys.exit("pbxproj self-check failed: undefined=%s orphans=%s" % (undefined, orphans))
    for label, files in (("app", app_files), ("tests", test_files)):
        dup = [n for n, c in collections.Counter(os.path.basename(f) for f in files).items() if c > 1]
        if dup:
            sys.exit("duplicate file names in the %s target (Swift needs unique names): %s" % (label, dup))
    if text.count("{") != text.count("}") or text.count("(") != text.count(")"):
        sys.exit("pbxproj self-check failed: unbalanced braces")

    path = os.path.join(ROOT, APP + ".xcodeproj", "project.pbxproj")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    old = open(path).read() if os.path.exists(path) else None
    if old != text:
        with open(path, "w") as f:
            f.write(text)
    print("%s: %d app files, %d test files, %d resource folders (%s)" % (
        os.path.relpath(path, ROOT), len(app_files), len(test_files), len(resources), "unchanged" if old == text else "written"))


if __name__ == "__main__":
    main()
