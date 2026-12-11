#!/usr/bin/env node
// Prepara la build iOS de Talía B (sencillo) en CI:
//  1. inyecta TALIA_BASE (secret de Actions) en capacitor.config.json
//  2. añade ATS permisivo + UIBackgroundModes:audio al Info.plist (imprescindible
//     para que la cola nativa siga sonando con el iPhone bloqueado y para HTTP
//     dentro del túnel «gaia», que no lleva TLS)
//  3. copia el icono provisional (lira definitiva llega al «vestir»)
// Sin token ni credenciales: nada de eso va en el repo (regla de PARA-LA-IA-DE-ALEX.md).
const fs = require('fs');
const path = require('path');
const plist = require('plist');

const ROOT = path.join(__dirname, '..');
const IOS = path.join(ROOT, 'ios');

const TALIA_BASE = process.env.TALIA_BASE || '';

// 1. capacitor.config.json: el WebView carga la página de Talía
const capCfgPath = path.join(ROOT, 'capacitor.config.json');
const capCfg = JSON.parse(fs.readFileSync(capCfgPath, 'utf8'));
capCfg.server = capCfg.server || {};
if (TALIA_BASE) {
  capCfg.server.url = TALIA_BASE;
  console.log('[prepare] capacitor.config.json →', TALIA_BASE);
} else {
  console.warn('[prepare] ⚠ sin TALIA_BASE: la app arrancará en la página de prueba local');
  delete capCfg.server.url;
}
capCfg.server.cleartext = true;
fs.writeFileSync(capCfgPath, JSON.stringify(capCfg, null, 2) + '\n');

// 2. Info.plist: ATS + audio en segundo plano
const appPlistPath = path.join(IOS, 'App', 'App', 'Info.plist');
const appObj = plist.parse(fs.readFileSync(appPlistPath, 'utf8'));
appObj.NSAppTransportSecurity = { NSAllowsArbitraryLoads: true, NSAllowsLocalNetworking: true };
const bg = new Set(appObj.UIBackgroundModes || []);
bg.add('audio');
appObj.UIBackgroundModes = Array.from(bg);
fs.writeFileSync(appPlistPath, plist.build(appObj) + '\n');
console.log('[prepare] Info.plist: ATS + UIBackgroundModes=' + appObj.UIBackgroundModes.join(','));

// 3. icono provisional (sin canal alfa, como exige iOS)
const iconSrc = path.join(ROOT, 'AppIcon-1024.png');
const iconDst = path.join(IOS, 'App', 'App', 'Assets.xcassets', 'AppIcon.appiconset');
if (fs.existsSync(iconSrc)) {
  const png = fs.readFileSync(iconSrc);
  const colorType = png[25];
  if (colorType === 6 || colorType === 4) {
    console.error('[prepare] ✖ AppIcon-1024.png tiene canal alfa: expórtalo como PNG RGB.');
    process.exit(1);
  }
  fs.copyFileSync(iconSrc, path.join(iconDst, 'AppIcon-1024.png'));
  fs.writeFileSync(path.join(iconDst, 'Contents.json'), JSON.stringify({
    images: [{ filename: 'AppIcon-1024.png', idiom: 'universal', platform: 'ios', size: '1024x1024' }],
    info: { author: 'xcode', version: 1 },
  }, null, 2) + '\n');
  console.log('[prepare] AppIcon 1024 instalado');
}

// 4. Share Extension heredada de la receta Doppel (inerte en Talía B, se mantiene
//    porque el proyecto ya la trae montada y probada)
require('./add-share-ext.js');
