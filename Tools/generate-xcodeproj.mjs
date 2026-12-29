#!/usr/bin/env node
// Generates CarromAimGuide.xcodeproj (project.pbxproj, shared scheme, workspace data) from the
// files on disk. Run from anywhere:  node Tools/generate-xcodeproj.mjs
//
// The generated project targets iOS 17+, links the local Swift package `Packages/CarromEngine`,
// and builds two targets:
//   - CarromAimGuide       (application)
//   - CarromAimGuideTests  (unit-test bundle hosted by the app, runs the engine test suite)

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const ROOT = path.resolve(path.dirname(__filename), '..');
const PROJECT_NAME = 'CarromAimGuide';
const APP_TARGET = 'CarromAimGuide';
const TEST_TARGET = 'CarromAimGuideTests';
const BUNDLE_ID = 'com.carromguide.app';
const DEPLOYMENT_TARGET = '17.0';
const SWIFT_VERSION = '5.0';
const PACKAGE_NAME = 'CarromEngine';
const PACKAGE_RELATIVE_PATH = 'Packages/CarromEngine';

// ---------------------------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------------------------

function id(key) {
  return crypto.createHash('md5').update(key).digest('hex').slice(0, 24).toUpperCase();
}

function quote(value) {
  const s = String(value);
  if (/^[A-Za-z0-9_./]+$/.test(s) && !s.startsWith('//')) return s;
  return '"' + s.replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\n/g, '\\n') + '"';
}

function list(items, indent) {
  return '(\n' + items.map((item) => `${indent}\t${item},\n`).join('') + `${indent})`;
}

function walk(dir, base = dir) {
  if (!fs.existsSync(dir)) return [];
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === '.DS_Store' || entry.name === 'Contents.json' && dir.endsWith('.xcassets')) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...walk(full, base));
    } else {
      out.push(path.relative(base, full).split(path.sep).join('/'));
    }
  }
  return out;
}

// ---------------------------------------------------------------------------------------------
// Discover files
// ---------------------------------------------------------------------------------------------

const appSources = walk(path.join(ROOT, 'CarromAimGuide'))
  .filter((rel) => rel.endsWith('.swift') && !rel.startsWith('Resources/'))
  .sort();
const testSources = walk(path.join(ROOT, 'Tests', 'CarromAimGuideTests'))
  .filter((rel) => rel.endsWith('.swift'))
  .sort();

if (appSources.length === 0) {
  console.error('No app sources found under CarromAimGuide/.');
  process.exit(1);
}
if (testSources.length === 0) {
  console.error('No test sources found under Tests/CarromAimGuideTests/.');
  process.exit(1);
}

// Resource entries (asset catalogs are single folder references).
const appResources = [
  { rel: 'Resources/Assets.xcassets', type: 'folder.assetcatalog' },
  { rel: 'Resources/PrivacyInfo.xcprivacy', type: 'text.plist.xml' }
];
const plistRel = 'Resources/Info.plist';

// ---------------------------------------------------------------------------------------------
// Object IDs
// ---------------------------------------------------------------------------------------------

const PROJECT_ID = id('project');
const MAIN_GROUP_ID = id('group:<main>');
const PRODUCTS_GROUP_ID = id('group:<products>');
const APP_TARGET_ID = id(`target:${APP_TARGET}`);
const TEST_TARGET_ID = id(`target:${TEST_TARGET}`);
const APP_PRODUCT_ID = id(`product:${APP_TARGET}.app`);
const TEST_PRODUCT_ID = id(`product:${TEST_TARGET}.xctest`);
const APP_SOURCES_PHASE = id('phase:app:sources');
const APP_FRAMEWORKS_PHASE = id('phase:app:frameworks');
const APP_RESOURCES_PHASE = id('phase:app:resources');
const TEST_SOURCES_PHASE = id('phase:test:sources');
const TEST_FRAMEWORKS_PHASE = id('phase:test:frameworks');
const TEST_RESOURCES_PHASE = id('phase:test:resources');
const PROJECT_CONFIG_LIST = id('configlist:project');
const APP_CONFIG_LIST = id('configlist:app');
const TEST_CONFIG_LIST = id('configlist:test');
const PROJECT_DEBUG = id('config:project:debug');
const PROJECT_RELEASE = id('config:project:release');
const APP_DEBUG = id('config:app:debug');
const APP_RELEASE = id('config:app:release');
const TEST_DEBUG = id('config:test:debug');
const TEST_RELEASE = id('config:test:release');
const PACKAGE_REF_ID = id('package:local');
const APP_PACKAGE_DEP = id('package:dep:app');
const TEST_PACKAGE_DEP = id('package:dep:test');
const APP_PACKAGE_BUILD_FILE = id('buildfile:app:package');
const TEST_PACKAGE_BUILD_FILE = id('buildfile:test:package');
const TEST_TARGET_DEPENDENCY = id('dependency:test->app');
const TEST_CONTAINER_PROXY = id('proxy:test->app');

// ---------------------------------------------------------------------------------------------
// File references (app sources, resources, tests)
// ---------------------------------------------------------------------------------------------

/** @type {Map<string, {id:string, rel:string, name:string, type:string}>} */
const fileRefs = new Map();

function fileType(rel) {
  if (rel.endsWith('.swift')) return 'sourcecode.swift';
  if (rel.endsWith('.xcassets')) return 'folder.assetcatalog';
  if (rel.endsWith('.plist') || rel.endsWith('.xcprivacy')) return 'text.plist.xml';
  if (rel.endsWith('.json')) return 'text.json';
  return 'text';
}

function registerFile(prefix, rel, type) {
  const key = `${prefix}/${rel}`;
  fileRefs.set(key, { id: id(`fileref:${key}`), rel, name: path.posix.basename(rel), type: type ?? fileType(rel) });
  return key;
}

for (const rel of appSources) registerFile('app', rel);
for (const res of appResources) registerFile('app', res.rel, res.type);
registerFile('app', plistRel, 'text.plist.xml');
for (const rel of testSources) registerFile('test', rel);

// ---------------------------------------------------------------------------------------------
// Groups (mirror the folder tree on disk)
// ---------------------------------------------------------------------------------------------

/**
 * @typedef {{ id: string, name: string, path: string | null, kind: 'group', children: Array<any> }} GroupNode
 * @typedef {{ id: string, name: string, path: string, kind: 'file', fileKey: string }} FileNode
 */

function insert(nodes, segments, fileNode) {
  if (segments.length === 1) {
    nodes.push(fileNode);
    return;
  }
  const dir = segments[0];
  let group = nodes.find((n) => n.kind === 'group' && n.name === dir);
  if (!group) {
    group = { id: id(`group:${groupKey(nodes)}/${dir}`), name: dir, path: dir, kind: 'group', children: [] };
    nodes.push(group);
  }
  insert(group.children, segments.slice(1), fileNode);
}

function groupKey(nodes) {
  // Deterministic-enough key derived from the sibling ids already present.
  return nodes.map((n) => n.name).join('/');
}

function buildTree(rootName, entries) {
  const root = { id: id(`group:${rootName}`), name: rootName, path: rootName, kind: 'group', children: [] };
  for (const entry of entries) {
    const segments = entry.rel.split('/');
    const fileNode = { id: entry.id, name: entry.name, path: entry.name, kind: 'file' };
    if (segments.length === 1) {
      root.children.push(fileNode);
    } else {
      insert(root.children, segments, fileNode);
    }
  }
  // Re-key groups deterministically from their full path inside the root.
  const rekey = (node, prefix) => {
    if (node.kind !== 'group') return; // file nodes keep the ID of their PBXFileReference
    node.id = id(`group:${prefix}`);
    for (const child of node.children) rekey(child, `${prefix}/${child.name}`);
  };
  rekey(root, root.name);
  sortTree(root);
  return root;
}

function sortTree(node) {
  if (node.kind !== 'group') return;
  node.children.sort((a, b) => {
    if (a.kind !== b.kind) return a.kind === 'group' ? -1 : 1;
    return a.name.localeCompare(b.name);
  });
  for (const child of node.children) sortTree(child);
}

const appEntries = [
  ...appSources.map((rel) => fileRefs.get(`app/${rel}`)),
  ...appResources.map((res) => fileRefs.get(`app/${res.rel}`)),
  fileRefs.get(`app/${plistRel}`)
].map((f) => ({ id: f.id, rel: f.rel, name: f.name }));
const appTree = buildTree(APP_TARGET, appEntries);

const testEntries = testSources.map((rel) => {
  const f = fileRefs.get(`test/${rel}`);
  return { id: f.id, rel: rel, name: f.name };
});
const testTree = buildTree(TEST_TARGET, testEntries);
// Test sources live under Tests/CarromAimGuideTests/, not next to the app sources.
testTree.path = 'Tests/CarromAimGuideTests';

const productsGroup = {
  id: PRODUCTS_GROUP_ID,
  name: 'Products',
  path: null,
  kind: 'group',
  children: [
    { id: APP_PRODUCT_ID, name: `${APP_TARGET}.app`, path: `${APP_TARGET}.app`, kind: 'product' },
    { id: TEST_PRODUCT_ID, name: `${TEST_TARGET}.xctest`, path: `${TEST_TARGET}.xctest`, kind: 'product' }
  ]
};

const mainGroup = {
  id: MAIN_GROUP_ID,
  name: '',
  path: null,
  kind: 'group',
  children: [appTree, testTree, productsGroup]
};

// ---------------------------------------------------------------------------------------------
// Build files
// ---------------------------------------------------------------------------------------------

const appSourceBuildFiles = appSources.map((rel) => ({ id: id(`buildfile:app:src:${rel}`), fileRef: fileRefs.get(`app/${rel}`).id, label: rel }));
const appResourceBuildFiles = appResources.map((res) => ({ id: id(`buildfile:app:res:${res.rel}`), fileRef: fileRefs.get(`app/${res.rel}`).id, label: res.rel }));
const testSourceBuildFiles = testSources.map((rel) => ({ id: id(`buildfile:test:src:${rel}`), fileRef: fileRefs.get(`test/${rel}`).id, label: rel }));

// ---------------------------------------------------------------------------------------------
// pbxproj emission
// ---------------------------------------------------------------------------------------------

const lines = [];
const p = (s = '') => lines.push(s);

function section(name, body) {
  p(`/* Begin ${name} section */`);
  body();
  p(`/* End ${name} section */`);
  p();
}

p('// !$*UTF8*$!');
p('{');
p('\tarchiveVersion = 1;');
p('\tclasses = {');
p('\t};');
p('\tobjectVersion = 56;');
p('\tobjects = {');
p();

section('PBXBuildFile', () => {
  for (const b of appSourceBuildFiles) {
    p(`\t\t${b.id} /* ${b.label} in Sources */ = {isa = PBXBuildFile; fileRef = ${b.fileRef} /* ${path.posix.basename(b.label)} */; };`);
  }
  for (const b of appResourceBuildFiles) {
    p(`\t\t${b.id} /* ${b.label} in Resources */ = {isa = PBXBuildFile; fileRef = ${b.fileRef} /* ${path.posix.basename(b.label)} */; };`);
  }
  p(`\t\t${APP_PACKAGE_BUILD_FILE} /* ${PACKAGE_NAME} in Frameworks */ = {isa = PBXBuildFile; productRef = ${APP_PACKAGE_DEP} /* ${PACKAGE_NAME} */; };`);
  for (const b of testSourceBuildFiles) {
    p(`\t\t${b.id} /* ${b.label} in Sources */ = {isa = PBXBuildFile; fileRef = ${b.fileRef} /* ${path.posix.basename(b.label)} */; };`);
  }
  p(`\t\t${TEST_PACKAGE_BUILD_FILE} /* ${PACKAGE_NAME} in Frameworks */ = {isa = PBXBuildFile; productRef = ${TEST_PACKAGE_DEP} /* ${PACKAGE_NAME} */; };`);
});

section('PBXContainerItemProxy', () => {
  p(`\t\t${TEST_CONTAINER_PROXY} /* PBXContainerItemProxy */ = {`);
  p('\t\t\tisa = PBXContainerItemProxy;');
  p(`\t\t\tcontainerPortal = ${PROJECT_ID} /* Project object */;`);
  p('\t\t\tproxyType = 1;');
  p(`\t\t\tremoteGlobalIDString = ${APP_TARGET_ID};`);
  p(`\t\t\tremoteInfo = ${APP_TARGET};`);
  p('\t\t};');
});

section('PBXFileReference', () => {
  for (const f of fileRefs.values()) {
    p(`\t\t${f.id} /* ${f.name} */ = {isa = PBXFileReference; lastKnownFileType = ${f.type}; path = ${quote(f.name)}; sourceTree = "<group>"; };`);
  }
  p(`\t\t${APP_PRODUCT_ID} /* ${APP_TARGET}.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = ${APP_TARGET}.app; sourceTree = BUILT_PRODUCTS_DIR; };`);
  p(`\t\t${TEST_PRODUCT_ID} /* ${TEST_TARGET}.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = ${TEST_TARGET}.xctest; sourceTree = BUILT_PRODUCTS_DIR; };`);
});

section('PBXFrameworksBuildPhase', () => {
  p(`\t\t${APP_FRAMEWORKS_PHASE} /* Frameworks */ = {`);
  p('\t\t\tisa = PBXFrameworksBuildPhase;');
  p('\t\t\tbuildActionMask = 2147483647;');
  p('\t\t\tfiles = (');
  p(`\t\t\t\t${APP_PACKAGE_BUILD_FILE} /* ${PACKAGE_NAME} in Frameworks */,`);
  p('\t\t\t);');
  p('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
  p('\t\t};');
  p(`\t\t${TEST_FRAMEWORKS_PHASE} /* Frameworks */ = {`);
  p('\t\t\tisa = PBXFrameworksBuildPhase;');
  p('\t\t\tbuildActionMask = 2147483647;');
  p('\t\t\tfiles = (');
  p(`\t\t\t\t${TEST_PACKAGE_BUILD_FILE} /* ${PACKAGE_NAME} in Frameworks */,`);
  p('\t\t\t);');
  p('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
  p('\t\t};');
});

function emitGroup(node, indent = '\t\t') {
  if (node.kind === 'file') {
    return; // emitted by parent's children list
  }
  p(`${indent}${node.id} /* ${node.name || 'Main'} */ = {`);
  p(`${indent}\tisa = PBXGroup;`);
  p(`${indent}\tchildren = (`);
  for (const child of node.children) {
    const comment = child.kind === 'group' ? child.name : child.name;
    p(`${indent}\t\t${child.id} /* ${comment} */,`);
  }
  p(`${indent}\t);`);
  if (node.path !== null) {
    p(`${indent}\tpath = ${quote(node.path)};`);
  } else {
    p(`${indent}\tname = ${quote(node.name || 'Main')};`);
  }
  p(`${indent}\tsourceTree = "<group>";`);
  p(`${indent}};`);
  for (const child of node.children) {
    if (child.kind === 'group') emitGroup(child, indent);
  }
}

section('PBXGroup', () => {
  emitGroup(mainGroup);
});

section('PBXNativeTarget', () => {
  p(`\t\t${APP_TARGET_ID} /* ${APP_TARGET} */ = {`);
  p('\t\t\tisa = PBXNativeTarget;');
  p(`\t\t\tbuildConfigurationList = ${APP_CONFIG_LIST} /* Build configuration list for PBXNativeTarget "${APP_TARGET}" */;`);
  p('\t\t\tbuildPhases = (');
  p(`\t\t\t\t${APP_SOURCES_PHASE} /* Sources */,`);
  p(`\t\t\t\t${APP_FRAMEWORKS_PHASE} /* Frameworks */,`);
  p(`\t\t\t\t${APP_RESOURCES_PHASE} /* Resources */,`);
  p('\t\t\t);');
  p('\t\t\tbuildRules = (');
  p('\t\t\t);');
  p('\t\t\tdependencies = (');
  p('\t\t\t);');
  p(`\t\t\tname = ${APP_TARGET};`);
  p('\t\t\tpackageProductDependencies = (');
  p(`\t\t\t\t${APP_PACKAGE_DEP} /* ${PACKAGE_NAME} */,`);
  p('\t\t\t);');
  p(`\t\t\tproductName = ${APP_TARGET};`);
  p(`\t\t\tproductReference = ${APP_PRODUCT_ID} /* ${APP_TARGET}.app */;`);
  p('\t\t\tproductType = "com.apple.product-type.application";');
  p('\t\t};');
  p(`\t\t${TEST_TARGET_ID} /* ${TEST_TARGET} */ = {`);
  p('\t\t\tisa = PBXNativeTarget;');
  p(`\t\t\tbuildConfigurationList = ${TEST_CONFIG_LIST} /* Build configuration list for PBXNativeTarget "${TEST_TARGET}" */;`);
  p('\t\t\tbuildPhases = (');
  p(`\t\t\t\t${TEST_SOURCES_PHASE} /* Sources */,`);
  p(`\t\t\t\t${TEST_FRAMEWORKS_PHASE} /* Frameworks */,`);
  p(`\t\t\t\t${TEST_RESOURCES_PHASE} /* Resources */,`);
  p('\t\t\t);');
  p('\t\t\tbuildRules = (');
  p('\t\t\t);');
  p('\t\t\tdependencies = (');
  p(`\t\t\t\t${TEST_TARGET_DEPENDENCY} /* PBXTargetDependency */,`);
  p('\t\t\t);');
  p(`\t\t\tname = ${TEST_TARGET};`);
  p('\t\t\tpackageProductDependencies = (');
  p(`\t\t\t\t${TEST_PACKAGE_DEP} /* ${PACKAGE_NAME} */,`);
  p('\t\t\t);');
  p(`\t\t\tproductName = ${TEST_TARGET};`);
  p(`\t\t\tproductReference = ${TEST_PRODUCT_ID} /* ${TEST_TARGET}.xctest */;`);
  p('\t\t\tproductType = "com.apple.product-type.bundle.unit-test";');
  p('\t\t};');
});

section('PBXProject', () => {
  p(`\t\t${PROJECT_ID} /* Project object */ = {`);
  p('\t\t\tisa = PBXProject;');
  p('\t\t\tattributes = {');
  p('\t\t\t\tBuildIndependentTargetsInParallel = 1;');
  p('\t\t\t\tLastSwiftUpdateCheck = 2700;');
  p('\t\t\t\tLastUpgradeCheck = 2700;');
  p('\t\t\t\tTargetAttributes = {');
  p(`\t\t\t\t\t${APP_TARGET_ID} = {`);
  p('\t\t\t\t\t\tCreatedOnToolsVersion = 27.0;');
  p('\t\t\t\t\t};');
  p(`\t\t\t\t\t${TEST_TARGET_ID} = {`);
  p('\t\t\t\t\t\tCreatedOnToolsVersion = 27.0;');
  p(`\t\t\t\t\t\tTestTargetID = ${APP_TARGET_ID};`);
  p('\t\t\t\t\t};');
  p('\t\t\t\t};');
  p('\t\t\t};');
  p(`\t\t\tbuildConfigurationList = ${PROJECT_CONFIG_LIST} /* Build configuration list for PBXProject "${PROJECT_NAME}" */;`);
  p('\t\t\tcompatibilityVersion = "Xcode 14.0";');
  p('\t\t\tdevelopmentRegion = en;');
  p('\t\t\thasScannedForEncodings = 0;');
  p('\t\t\tknownRegions = (');
  p('\t\t\t\ten,');
  p('\t\t\t\tBase,');
  p('\t\t\t);');
  p(`\t\t\tmainGroup = ${MAIN_GROUP_ID};`);
  p(`\t\t\tpackageReferences = (`);
  p(`\t\t\t\t${PACKAGE_REF_ID} /* XCLocalSwiftPackageReference "${PACKAGE_RELATIVE_PATH}" */,`);
  p('\t\t\t);');
  p(`\t\t\tproductRefGroup = ${PRODUCTS_GROUP_ID} /* Products */;`);
  p('\t\t\tprojectDirPath = "";');
  p('\t\t\tprojectRoot = "";');
  p('\t\t\ttargets = (');
  p(`\t\t\t\t${APP_TARGET_ID} /* ${APP_TARGET} */,`);
  p(`\t\t\t\t${TEST_TARGET_ID} /* ${TEST_TARGET} */,`);
  p('\t\t\t);');
  p('\t\t};');
});

section('PBXResourcesBuildPhase', () => {
  p(`\t\t${APP_RESOURCES_PHASE} /* Resources */ = {`);
  p('\t\t\tisa = PBXResourcesBuildPhase;');
  p('\t\t\tbuildActionMask = 2147483647;');
  p('\t\t\tfiles = (');
  for (const b of appResourceBuildFiles) {
    p(`\t\t\t\t${b.id} /* ${path.posix.basename(b.label)} in Resources */,`);
  }
  p('\t\t\t);');
  p('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
  p('\t\t};');
  p(`\t\t${TEST_RESOURCES_PHASE} /* Resources */ = {`);
  p('\t\t\tisa = PBXResourcesBuildPhase;');
  p('\t\t\tbuildActionMask = 2147483647;');
  p('\t\t\tfiles = (');
  p('\t\t\t);');
  p('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
  p('\t\t};');
});

section('PBXSourcesBuildPhase', () => {
  p(`\t\t${APP_SOURCES_PHASE} /* Sources */ = {`);
  p('\t\t\tisa = PBXSourcesBuildPhase;');
  p('\t\t\tbuildActionMask = 2147483647;');
  p('\t\t\tfiles = (');
  for (const b of appSourceBuildFiles) {
    p(`\t\t\t\t${b.id} /* ${path.posix.basename(b.label)} in Sources */,`);
  }
  p('\t\t\t);');
  p('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
  p('\t\t};');
  p(`\t\t${TEST_SOURCES_PHASE} /* Sources */ = {`);
  p('\t\t\tisa = PBXSourcesBuildPhase;');
  p('\t\t\tbuildActionMask = 2147483647;');
  p('\t\t\tfiles = (');
  for (const b of testSourceBuildFiles) {
    p(`\t\t\t\t${b.id} /* ${path.posix.basename(b.label)} in Sources */,`);
  }
  p('\t\t\t);');
  p('\t\t\trunOnlyForDeploymentPostprocessing = 0;');
  p('\t\t};');
});

section('PBXTargetDependency', () => {
  p(`\t\t${TEST_TARGET_DEPENDENCY} /* PBXTargetDependency */ = {`);
  p('\t\t\tisa = PBXTargetDependency;');
  p(`\t\t\ttarget = ${APP_TARGET_ID} /* ${APP_TARGET} */;`);
  p(`\t\t\ttargetProxy = ${TEST_CONTAINER_PROXY} /* PBXContainerItemProxy */;`);
  p('\t\t};');
});

// Build configurations -----------------------------------------------------------------------

const projectCommonSettings = {
  ALWAYS_SEARCH_USER_PATHS: 'NO',
  CLANG_ANALYZER_NONNULL: 'YES',
  CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION: 'YES_AGGRESSIVE',
  CLANG_CXX_LANGUAGE_STANDARD: '"gnu++20"',
  CLANG_ENABLE_MODULES: 'YES',
  CLANG_ENABLE_OBJC_ARC: 'YES',
  CLANG_ENABLE_OBJC_WEAK: 'YES',
  CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING: 'YES',
  CLANG_WARN_BOOL_CONVERSION: 'YES',
  CLANG_WARN_COMMA: 'YES',
  CLANG_WARN_CONSTANT_CONVERSION: 'YES',
  CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS: 'YES',
  CLANG_WARN_DIRECT_OBJC_ISA_USAGE: 'YES_ERROR',
  CLANG_WARN_DOCUMENTATION_COMMENTS: 'YES',
  CLANG_WARN_EMPTY_BODY: 'YES',
  CLANG_WARN_ENUM_CONVERSION: 'YES',
  CLANG_WARN_INFINITE_RECURSION: 'YES',
  CLANG_WARN_INT_CONVERSION: 'YES',
  CLANG_WARN_NON_LITERAL_NULL_CONVERSION: 'YES',
  CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF: 'YES',
  CLANG_WARN_OBJC_LITERAL_CONVERSION: 'YES',
  CLANG_WARN_OBJC_ROOT_CLASS: 'YES_ERROR',
  CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER: 'YES',
  CLANG_WARN_RANGE_LOOP_ANALYSIS: 'YES',
  CLANG_WARN_STRICT_PROTOTYPES: 'YES',
  CLANG_WARN_SUSPICIOUS_MOVE: 'YES',
  CLANG_WARN_UNGUARDED_AVAILABILITY: 'YES_AGGRESSIVE',
  CLANG_WARN_UNREACHABLE_CODE: 'YES',
  CLANG_WARN__DUPLICATE_METHOD_MATCH: 'YES',
  COPY_PHASE_STRIP: 'NO',
  ENABLE_STRICT_OBJC_MSGSEND: 'YES',
  ENABLE_USER_SCRIPT_SANDBOXING: 'YES',
  GCC_C_LANGUAGE_STANDARD: 'gnu17',
  GCC_NO_COMMON_BLOCKS: 'YES',
  GCC_WARN_64_TO_32_BIT_CONVERSION: 'YES',
  GCC_WARN_ABOUT_RETURN_TYPE: 'YES_ERROR',
  GCC_WARN_UNDECLARED_SELECTOR: 'YES',
  GCC_WARN_UNINITIALIZED_AUTOS: 'YES_AGGRESSIVE',
  GCC_WARN_UNUSED_FUNCTION: 'YES',
  GCC_WARN_UNUSED_VARIABLE: 'YES',
  IPHONEOS_DEPLOYMENT_TARGET: DEPLOYMENT_TARGET,
  LOCALIZATION_PREFERS_STRING_CATALOGS: 'YES',
  MTL_FAST_MATH: 'YES',
  SDKROOT: 'iphoneos',
  SWIFT_VERSION: SWIFT_VERSION
};

const projectDebugSettings = {
  ...projectCommonSettings,
  DEBUG_INFORMATION_FORMAT: 'dwarf',
  ENABLE_TESTABILITY: 'YES',
  GCC_DYNAMIC_NO_PIC: 'NO',
  GCC_OPTIMIZATION_LEVEL: '0',
  GCC_PREPROCESSOR_DEFINITIONS: ['"DEBUG=1"', '"$(inherited)"'],
  MTL_ENABLE_DEBUG_INFO: 'INCLUDE_SOURCE',
  ONLY_ACTIVE_ARCH: 'YES',
  SWIFT_ACTIVE_COMPILATION_CONDITIONS: ['DEBUG', '"$(inherited)"'],
  SWIFT_OPTIMIZATION_LEVEL: '"-Onone"'
};

const projectReleaseSettings = {
  ...projectCommonSettings,
  DEBUG_INFORMATION_FORMAT: '"dwarf-with-dsym"',
  ENABLE_NS_ASSERTIONS: 'NO',
  MTL_ENABLE_DEBUG_INFO: 'NO',
  SWIFT_COMPILATION_MODE: 'wholemodule',
  VALIDATE_PRODUCT: 'YES'
};

const appCommonSettings = {
  ASSETCATALOG_COMPILER_APPICON_NAME: 'AppIcon',
  ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: 'AccentColor',
  CODE_SIGN_STYLE: 'Automatic',
  CURRENT_PROJECT_VERSION: '1',
  DEVELOPMENT_TEAM: '""',
  ENABLE_PREVIEWS: 'YES',
  GENERATE_INFOPLIST_FILE: 'NO',
  INFOPLIST_FILE: 'CarromAimGuide/Resources/Info.plist',
  IPHONEOS_DEPLOYMENT_TARGET: DEPLOYMENT_TARGET,
  LD_RUNPATH_SEARCH_PATHS: ['"$(inherited)"', '"@executable_path/Frameworks"'],
  MARKETING_VERSION: '1.0',
  PRODUCT_BUNDLE_IDENTIFIER: BUNDLE_ID,
  PRODUCT_NAME: '"$(TARGET_NAME)"',
  SUPPORTED_PLATFORMS: '"iphoneos iphonesimulator"',
  SUPPORTS_MACCATALYST: 'NO',
  SWIFT_EMIT_LOC_STRINGS: 'YES',
  SWIFT_STRICT_CONCURRENCY: 'minimal',
  SWIFT_VERSION: SWIFT_VERSION,
  TARGETED_DEVICE_FAMILY: '1'
};

const testCommonSettings = {
  BUNDLE_LOADER: '"$(TEST_HOST)"',
  CODE_SIGN_STYLE: 'Automatic',
  CURRENT_PROJECT_VERSION: '1',
  DEVELOPMENT_TEAM: '""',
  GENERATE_INFOPLIST_FILE: 'YES',
  IPHONEOS_DEPLOYMENT_TARGET: DEPLOYMENT_TARGET,
  MARKETING_VERSION: '1.0',
  PRODUCT_BUNDLE_IDENTIFIER: `${BUNDLE_ID}.tests`,
  PRODUCT_NAME: '"$(TARGET_NAME)"',
  SUPPORTED_PLATFORMS: '"iphoneos iphonesimulator"',
  SWIFT_EMIT_LOC_STRINGS: 'NO',
  SWIFT_STRICT_CONCURRENCY: 'minimal',
  SWIFT_VERSION: SWIFT_VERSION,
  TARGETED_DEVICE_FAMILY: '1',
  TEST_HOST: '"$(BUILT_PRODUCTS_DIR)/CarromAimGuide.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/CarromAimGuide"'
};

function emitBuildConfiguration(cfgId, name, settings) {
  p(`\t\t${cfgId} /* ${name} */ = {`);
  p('\t\t\tisa = XCBuildConfiguration;');
  p('\t\t\tbuildSettings = {');
  for (const key of Object.keys(settings).sort()) {
    const value = settings[key];
    if (Array.isArray(value)) {
      p(`\t\t\t\t${key} = (`);
      for (const item of value) p(`\t\t\t\t\t${item},`);
      p('\t\t\t\t);');
    } else {
      p(`\t\t\t\t${key} = ${value};`);
    }
  }
  p('\t\t\t};');
  p(`\t\t\tname = ${name};`);
  p('\t\t};');
}

section('XCBuildConfiguration', () => {
  emitBuildConfiguration(PROJECT_DEBUG, 'Debug', projectDebugSettings);
  emitBuildConfiguration(PROJECT_RELEASE, 'Release', projectReleaseSettings);
  emitBuildConfiguration(APP_DEBUG, 'Debug', appCommonSettings);
  emitBuildConfiguration(APP_RELEASE, 'Release', appCommonSettings);
  emitBuildConfiguration(TEST_DEBUG, 'Debug', testCommonSettings);
  emitBuildConfiguration(TEST_RELEASE, 'Release', testCommonSettings);
});

section('XCConfigurationList', () => {
  function emitConfigList(listId, label, debugId, releaseId) {
    p(`\t\t${listId} /* Build configuration list for ${label} */ = {`);
    p('\t\t\tisa = XCConfigurationList;');
    p('\t\t\tbuildConfigurations = (');
    p(`\t\t\t\t${debugId} /* Debug */,`);
    p(`\t\t\t\t${releaseId} /* Release */,`);
    p('\t\t\t);');
    p('\t\t\tdefaultConfigurationIsVisible = 0;');
    p('\t\t\tdefaultConfigurationName = Release;');
    p('\t\t};');
  }
  emitConfigList(PROJECT_CONFIG_LIST, `PBXProject "${PROJECT_NAME}"`, PROJECT_DEBUG, PROJECT_RELEASE);
  emitConfigList(APP_CONFIG_LIST, `PBXNativeTarget "${APP_TARGET}"`, APP_DEBUG, APP_RELEASE);
  emitConfigList(TEST_CONFIG_LIST, `PBXNativeTarget "${TEST_TARGET}"`, TEST_DEBUG, TEST_RELEASE);
});

section('XCLocalSwiftPackageReference', () => {
  p(`\t\t${PACKAGE_REF_ID} /* XCLocalSwiftPackageReference "${PACKAGE_RELATIVE_PATH}" */ = {`);
  p('\t\t\tisa = XCLocalSwiftPackageReference;');
  p(`\t\t\trelativePath = ${PACKAGE_RELATIVE_PATH};`);
  p('\t\t};');
});

section('XCSwiftPackageProductDependency', () => {
  for (const [depId, label] of [[APP_PACKAGE_DEP, 'app'], [TEST_PACKAGE_DEP, 'test']]) {
    p(`\t\t${depId} /* ${PACKAGE_NAME} */ = {`);
    p('\t\t\tisa = XCSwiftPackageProductDependency;');
    p(`\t\t\tpackage = ${PACKAGE_REF_ID} /* XCLocalSwiftPackageReference "${PACKAGE_RELATIVE_PATH}" */;`);
    p(`\t\t\tproductName = ${PACKAGE_NAME};`);
    p('\t\t};');
  }
});

p('\t};');
p(`\trootObject = ${PROJECT_ID} /* Project object */;`);
p('}');
p('');

// ---------------------------------------------------------------------------------------------
// Scheme
// ---------------------------------------------------------------------------------------------

const scheme = `<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "2700"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "${APP_TARGET_ID}"
               BuildableName = "${APP_TARGET}.app"
               BlueprintName = "${APP_TARGET}"
               ReferencedContainer = "container:${PROJECT_NAME}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "${TEST_TARGET_ID}"
               BuildableName = "${TEST_TARGET}.xctest"
               BlueprintName = "${TEST_TARGET}"
               ReferencedContainer = "container:${PROJECT_NAME}.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "${APP_TARGET_ID}"
            BuildableName = "${APP_TARGET}.app"
            BlueprintName = "${APP_TARGET}"
            ReferencedContainer = "container:${PROJECT_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "${APP_TARGET_ID}"
            BuildableName = "${APP_TARGET}.app"
            BlueprintName = "${APP_TARGET}"
            ReferencedContainer = "container:${PROJECT_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
`;

const workspaceData = `<?xml version="1.0" encoding="UTF-8"?>
<Workspace
   version = "1.0">
   <FileRef
      location = "self:">
   </FileRef>
</Workspace>
`;

// ---------------------------------------------------------------------------------------------
// Write everything
// ---------------------------------------------------------------------------------------------

const projectDir = path.join(ROOT, `${PROJECT_NAME}.xcodeproj`);
const xcsharedDir = path.join(projectDir, 'xcshareddata', 'xcschemes');
const workspaceDir = path.join(projectDir, 'project.xcworkspace');
fs.mkdirSync(xcsharedDir, { recursive: true });
fs.mkdirSync(workspaceDir, { recursive: true });

fs.writeFileSync(path.join(projectDir, 'project.pbxproj'), lines.join('\n'), 'utf8');
fs.writeFileSync(path.join(xcsharedDir, `${PROJECT_NAME}.xcscheme`), scheme, 'utf8');
fs.writeFileSync(path.join(workspaceDir, 'contents.xcworkspacedata'), workspaceData, 'utf8');

console.log(`Generated ${PROJECT_NAME}.xcodeproj`);
console.log(`  app target sources : ${appSources.length}`);
console.log(`  app resources      : ${appResourceBuildFiles.length}`);
console.log(`  test sources       : ${testSources.length}`);
console.log(`  objects            : ${lines.filter((l) => l.includes('isa = ')).length}`);
