#!/usr/bin/env node
// Añade el target "DoppelShare" (Share Extension) al proyecto Xcode de Capacitor.
// Se ejecuta tras `npx cap sync ios` (idempotente: si ya existe, no duplica).
const xcode = require('xcode');
const fs = require('fs');
const path = require('path');

const projPath = path.join(__dirname, '..', 'ios', 'App', 'App.xcodeproj', 'project.pbxproj');
const p = xcode.project(projPath);

p.parse(() => {
  // ¿ya existe el target?
  const nativeTargets = p.pbxNativeTargetSection();
  for (const k in nativeTargets) {
    if (/comment = /.test(k)) continue;
    if (nativeTargets[k] && nativeTargets[k].name && nativeTargets[k].name.includes('DoppelShare')) {
      console.log('[share-ext] el target ya existe; no se duplica');
      process.exit(0);
    }
  }

  const target = p.addTarget('DoppelShare', 'app_extension', 'shareext', 'com.alexloureiro.doppel.share');
  console.log('[share-ext] target creado:', target.uuid);

  // el lib no añade las fases básicas al target nuevo: sin ellas no compila
  p.addBuildPhase([], 'PBXSourcesBuildPhase', 'Sources', target.uuid);
  p.addBuildPhase([], 'PBXFrameworksBuildPhase', 'Frameworks', target.uuid);
  p.addBuildPhase([], 'PBXResourcesBuildPhase', 'Resources', target.uuid);

  // corregir INFOPLIST_FILE (el lib asume shareext/shareext-Info.plist) y ajustar settings
  const bcs = p.pbxXCBuildConfigurationSection();
  for (const key in bcs) {
    if (/comment = /.test(key)) continue;
    const bc = bcs[key];
    if (!bc || !bc.buildSettings) continue;
    const ifs = bc.buildSettings.INFOPLIST_FILE || '';
    if (typeof ifs === 'string' && ifs.includes('shareext/shareext-Info.plist')) {
      bc.buildSettings.INFOPLIST_FILE = '"shareext/Info.plist"';
      Object.assign(bc.buildSettings, {
        IPHONEOS_DEPLOYMENT_TARGET: '"15.0"',
        TARGETED_DEVICE_FAMILY: '"1"',
        SWIFT_VERSION: '"5.0"',
        MARKETING_VERSION: '"1.0.0"',
        CURRENT_PROJECT_VERSION: '"1"',
        CODE_SIGN_STYLE: '"Automatic"',
        DEVELOPMENT_TEAM: '""',
        SWIFT_EMIT_LOC_STRINGS: 'YES',
        GCC_C_LANGUAGE_STANDARD: 'gnu11',
        CLANG_ENABLE_MODULES: 'YES',
        ENABLE_USER_SCRIPT_SANDBOXING: 'YES',
        GENERATE_INFOPLIST_FILE: 'NO',
      });
    }
  }

  // añadir el Swift al target, dentro de un grupo propio
  // grupo con la carpeta (clásico Xcode): grupo → shareext, fichero → nombre pelado
  const grp = p.addPbxGroup([], 'DoppelShare', 'shareext');
  // enganchar el grupo al grupo principal (mainGroup del proyecto) o al grupo 'App'
  const projSection = p.hash.project.objects.PBXGroup;
  const ppx = p.hash.project.objects.PBXProject;
  let mainKey = null;
  for (const k in ppx) {
    if (/comment = /.test(k) || !ppx[k] || !ppx[k].mainGroup) continue;
    mainKey = ppx[k].mainGroup; break;
  }
  let attached = false;
  for (const gk of [mainKey, 'App', 'Doppel']) {
    if (gk && projSection[gk] && Array.isArray(projSection[gk].children)) {
      if (!projSection[gk].children.some((c) => c.comment === 'DoppelShare')) {
        projSection[gk].children.push({ value: grp.uuid, comment: 'DoppelShare' });
      }
      attached = true; break;
    }
  }
  console.log('[share-ext] grupo enganchado:', attached);
  const file = p.addFile('ShareViewController.swift', grp.uuid, { target: target.uuid });
  file.target = target.uuid;
  file.uuid = p.generateUuid();
  p.addToPbxBuildFileSection(file);
  p.addToPbxSourcesBuildPhase(file);

  fs.writeFileSync(projPath, p.writeSync());
  console.log('[share-ext] project.pbxproj actualizado');
});
