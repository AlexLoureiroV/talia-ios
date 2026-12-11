# Talía (iOS) — proyecto de Álex

Apps para el iPhone de Álex que hablan con **Talía**, el servidor de música
(Navidrome + slskd) de la torre de Yago. Encargo completo en
`PARA-LA-IA-DE-ALEX.md` (repo Forgejo de Yago) y contexto en los correos de GAIA.

Fabricación 100 % desde Linux siguiendo `GUIA-APP-NATIVA-IPHONE-DESDE-LINUX.md`
(receta probada con Doppel): GitHub Actions en Mac → .ipa sin firmar →
AltServer-Linux NG por USB (Apple ID gratuito + 2FA).

## Las dos vías en sencillo

| | **A** (raíz del repo) | **B** (`mobile-native/`) |
|---|---|---|
| Base | Amperfy (GPL-3, Swift, cliente Subsonic nativo) | Capacitor + `@dwbn/capacitor-plugin-playlist` |
| Requisito | iOS 26+ | iOS 15+ |
| Cola con pantalla bloqueada | Reproductor nativo de Amperfy | AVQueuePlayer vía plugin |
| Workflow | `.github/workflows/ios.yml` | `.github/workflows/ios-b.yml` |

Cada push a `main` compila las dos y adjunta los `.ipa` sin firmar a la
release **sencillo**. Se instalan con AltServer-ng (contraseña normal de la
cuenta Apple + código de 6 dígitos; sin martillear).

## Estado

- [x] A: copia de Amperfy vestida de Talía, entitlements vaciados (sin CarPlay/Siri, vía documentada por el autor), CI verde
- [ ] A: pestaña «Conseguir» (slskd) — tras elegir ganadora
- [x] B: esqueleto Capacitor con cola nativa y página de prueba (5 canciones)
- [ ] B: página real de Talía servida por la torre
- [ ] Pruebas: bloqueado 10 min · botones de pantalla de bloqueo · fuera de casa
- [ ] Vestir la ganadora (nombre «Talía», lira, «Conseguir»)

## Secretos

Ningún secreto en el repo (regla del encargo). `TALIA_BASE` (opcional, URL de
Talía en el túnel «gaia») va como secret de Actions; sin él, la B arranca en
su página de prueba local.
