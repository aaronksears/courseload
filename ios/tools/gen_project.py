"""Writes CourseLoad.xcodeproj/project.pbxproj.

The project uses Xcode 16+ "synchronized folders": every file in App/, Core/, Glass/, Shared/
and Widgets/ is part of its target automatically, so adding a Swift file never
needs a project edit. Rerun this only to change targets or build settings:
    python3 ios/tools/gen_project.py
Check the diff afterwards: it drops what Xcode saved itself, like DEVELOPMENT_TEAM.
"""
import hashlib
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "CourseLoad.xcodeproj", "project.pbxproj")


def oid(name):
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()


I = {k: oid(k) for k in [
    "project", "mainGroup", "productsGroup", "configGroup",
    "appProduct", "widgetProduct", "xcconfig", "appInfo", "widgetInfo", "appEnt", "widgetEnt",
    "syncApp", "syncGlass", "syncCore", "syncShared", "syncWidgets",
    "appTarget", "widgetTarget",
    "appSources", "appFrameworks", "appResources", "appEmbed",
    "widgetSources", "widgetFrameworks", "widgetResources",
    "embedBuildFile", "proxy", "dependency",
    "projList", "projDebug", "projRelease",
    "appList", "appDebug", "appRelease",
    "widgetList", "widgetDebug", "widgetRelease",
]}

COMMON = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "COPY_PHASE_STRIP": "NO",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
    "SDKROOT": "iphoneos",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
}
DEBUG = {**COMMON, "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
         "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": '"DEBUG $(inherited)"',
         "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"', "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE"}
RELEASE = {**COMMON, "DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"', "ENABLE_NS_ASSERTIONS": "NO",
           "SWIFT_COMPILATION_MODE": "wholemodule", "VALIDATE_PRODUCT": "YES", "MTL_ENABLE_DEBUG_INFO": "NO"}
APP = {
    "ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES": "GlassIcon",
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_ENTITLEMENTS": "Config/App.entitlements",
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "NO",
    "INFOPLIST_FILE": "Config/App-Info.plist",
    "LD_RUNPATH_SEARCH_PATHS": '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/Frameworks",\n\t\t\t\t)',
    "PRODUCT_BUNDLE_IDENTIFIER": '"$(BUNDLE_ID_PREFIX)"',
    "PRODUCT_NAME": "CourseLoad",
    "TARGETED_DEVICE_FAMILY": '"1,2"',
}
WIDGET = {
    "CODE_SIGN_ENTITLEMENTS": "Config/Widgets.entitlements",
    "GENERATE_INFOPLIST_FILE": "NO",
    "INFOPLIST_FILE": '"Config/Widgets-Info.plist"',
    "LD_RUNPATH_SEARCH_PATHS": '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/Frameworks",\n\t\t\t\t\t"@executable_path/../../Frameworks",\n\t\t\t\t)',
    "PRODUCT_BUNDLE_IDENTIFIER": '"$(BUNDLE_ID_PREFIX).widgets"',
    "PRODUCT_NAME": "CourseLoadWidgets",
    "SKIP_INSTALL": "YES",
    "TARGETED_DEVICE_FAMILY": '"1,2"',
}


def settings(d):
    return "".join(f"\t\t\t\t{k} = {v};\n" for k, v in sorted(d.items()))


def config(key, name, d, base=None):
    b = f"\t\t\tbaseConfigurationReference = {I['xcconfig']} /* Shared.xcconfig */;\n" if base else ""
    return (f"\t\t{I[key]} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n{b}"
            f"\t\t\tbuildSettings = {{\n{settings(d)}\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n")


def conflist(key, d, r, label):
    return (f"\t\t{I[key]} /* Build configuration list for {label} */ = {{\n\t\t\tisa = XCConfigurationList;\n"
            f"\t\t\tbuildConfigurations = (\n\t\t\t\t{I[d]} /* Debug */,\n\t\t\t\t{I[r]} /* Release */,\n\t\t\t);\n"
            f"\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")


def fileref(key, path, ftype):
    return (f"\t\t{I[key]} /* {path} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; "
            f"path = {path}; sourceTree = \"<group>\"; }};\n")


def sync(key, path):
    return (f"\t\t{I[key]} /* {path} */ = {{isa = PBXFileSystemSynchronizedRootGroup; path = {path}; "
            f"sourceTree = \"<group>\"; }};\n")


def phase(key, isa, name):
    return (f"\t\t{I[key]} /* {name} */ = {{\n\t\t\tisa = {isa};\n\t\t\tbuildActionMask = 2147483647;\n"
            f"\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")


out = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 77;
\tobjects = {{

/* Begin PBXBuildFile section */
\t\t{I['embedBuildFile']} /* CourseLoadWidgets.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {I['widgetProduct']} /* CourseLoadWidgets.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
\t\t{I['proxy']} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {I['project']} /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {I['widgetTarget']};
\t\t\tremoteInfo = CourseLoadWidgets;
\t\t}};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
\t\t{I['appEmbed']} /* Embed Foundation Extensions */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t{I['embedBuildFile']} /* CourseLoadWidgets.appex in Embed Foundation Extensions */,
\t\t\t);
\t\t\tname = "Embed Foundation Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXFileReference section */
\t\t{I['appProduct']} /* CourseLoad.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = CourseLoad.app; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{I['widgetProduct']} /* CourseLoadWidgets.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = CourseLoadWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
{fileref('xcconfig', 'Shared.xcconfig', 'text.xcconfig')}{fileref('appInfo', '"App-Info.plist"', 'text.plist.xml')}{fileref('widgetInfo', '"Widgets-Info.plist"', 'text.plist.xml')}{fileref('appEnt', 'App.entitlements', 'text.plist.entitlements')}{fileref('widgetEnt', 'Widgets.entitlements', 'text.plist.entitlements')}/* End PBXFileReference section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
{sync('syncApp', 'App')}{sync('syncGlass', 'Glass')}{sync('syncCore', 'Core')}{sync('syncShared', 'Shared')}{sync('syncWidgets', 'Widgets')}/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
{phase('appFrameworks', 'PBXFrameworksBuildPhase', 'Frameworks')}{phase('widgetFrameworks', 'PBXFrameworksBuildPhase', 'Frameworks')}/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
\t\t{I['mainGroup']} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['syncApp']} /* App */,
\t\t\t\t{I['syncCore']} /* Core */,\n\t\t\t\t{I['syncGlass']} /* Glass */,
\t\t\t\t{I['syncShared']} /* Shared */,
\t\t\t\t{I['syncWidgets']} /* Widgets */,
\t\t\t\t{I['configGroup']} /* Config */,
\t\t\t\t{I['productsGroup']} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{I['configGroup']} /* Config */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['xcconfig']} /* Shared.xcconfig */,
\t\t\t\t{I['appInfo']} /* App-Info.plist */,
\t\t\t\t{I['widgetInfo']} /* Widgets-Info.plist */,
\t\t\t\t{I['appEnt']} /* App.entitlements */,
\t\t\t\t{I['widgetEnt']} /* Widgets.entitlements */,
\t\t\t);
\t\t\tpath = Config;
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{I['productsGroup']} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['appProduct']} /* CourseLoad.app */,
\t\t\t\t{I['widgetProduct']} /* CourseLoadWidgets.appex */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\t{I['appTarget']} /* CourseLoad */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {I['appList']} /* Build configuration list for PBXNativeTarget "CourseLoad" */;
\t\t\tbuildPhases = (
\t\t\t\t{I['appSources']} /* Sources */,
\t\t\t\t{I['appFrameworks']} /* Frameworks */,
\t\t\t\t{I['appResources']} /* Resources */,
\t\t\t\t{I['appEmbed']} /* Embed Foundation Extensions */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t\t{I['dependency']} /* PBXTargetDependency */,
\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\t{I['syncApp']} /* App */,
\t\t\t\t{I['syncCore']} /* Core */,\n\t\t\t\t{I['syncGlass']} /* Glass */,
\t\t\t\t{I['syncShared']} /* Shared */,
\t\t\t);
\t\t\tname = CourseLoad;
\t\t\tproductName = CourseLoad;
\t\t\tproductReference = {I['appProduct']} /* CourseLoad.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
\t\t{I['widgetTarget']} /* CourseLoadWidgets */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {I['widgetList']} /* Build configuration list for PBXNativeTarget "CourseLoadWidgets" */;
\t\t\tbuildPhases = (
\t\t\t\t{I['widgetSources']} /* Sources */,
\t\t\t\t{I['widgetFrameworks']} /* Frameworks */,
\t\t\t\t{I['widgetResources']} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\t{I['syncWidgets']} /* Widgets */,
\t\t\t\t{I['syncShared']} /* Shared */,
\t\t\t);
\t\t\tname = CourseLoadWidgets;
\t\t\tproductName = CourseLoadWidgets;
\t\t\tproductReference = {I['widgetProduct']} /* CourseLoadWidgets.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t{I['project']} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 1600;
\t\t\t\tLastUpgradeCheck = 1600;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{I['appTarget']} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;
\t\t\t\t\t}};
\t\t\t\t\t{I['widgetTarget']} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {I['projList']} /* Build configuration list for PBXProject "CourseLoad" */;
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {I['mainGroup']};
\t\t\tminimizedProjectReferenceProxies = 1;
\t\t\tpreferredProjectObjectVersion = 77;
\t\t\tproductRefGroup = {I['productsGroup']} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{I['appTarget']} /* CourseLoad */,
\t\t\t\t{I['widgetTarget']} /* CourseLoadWidgets */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
{phase('appResources', 'PBXResourcesBuildPhase', 'Resources')}{phase('widgetResources', 'PBXResourcesBuildPhase', 'Resources')}/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
{phase('appSources', 'PBXSourcesBuildPhase', 'Sources')}{phase('widgetSources', 'PBXSourcesBuildPhase', 'Sources')}/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
\t\t{I['dependency']} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {I['widgetTarget']} /* CourseLoadWidgets */;
\t\t\ttargetProxy = {I['proxy']} /* PBXContainerItemProxy */;
\t\t}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
{config('projDebug', 'Debug', DEBUG, base=True)}{config('projRelease', 'Release', RELEASE, base=True)}{config('appDebug', 'Debug', APP)}{config('appRelease', 'Release', APP)}{config('widgetDebug', 'Debug', WIDGET)}{config('widgetRelease', 'Release', WIDGET)}/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
{conflist('projList', 'projDebug', 'projRelease', 'PBXProject "CourseLoad"')}{conflist('appList', 'appDebug', 'appRelease', 'PBXNativeTarget "CourseLoad"')}{conflist('widgetList', 'widgetDebug', 'widgetRelease', 'PBXNativeTarget "CourseLoadWidgets"')}/* End XCConfigurationList section */
\t}};
\trootObject = {I['project']} /* Project object */;
}}
"""

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w") as f:
    f.write(out)
print("wrote", os.path.normpath(OUT))
