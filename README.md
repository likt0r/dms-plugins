# dms-plugins

Eigene Plugins/Widgets für [DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell)
(DMS) unter niri auf Fedora. Nachfolger der `likt0r/omarchy-*`-Plugins; der
Umstiegsplan mit der Portierungs-Tabelle liegt im dotfiles-Repo
(`docs/umstieg-niri-dms-fedora.md`).

Ein Plugin pro Verzeichnis, jeweils mit `plugin.json` (Manifest) und den
QML-Komponenten. Entwickelt wird mit dem offiziellen Skill `dms-plugin-dev`
aus dem DMS-Repo.

## Installation

`bin/apply` aus dem dotfiles-Repo verlinkt jedes Verzeichnis nach
`~/.config/DankMaterialShell/plugins/`. Von Hand:

```sh
ln -s ~/projects/private/dms-plugins/<name> ~/.config/DankMaterialShell/plugins/<name>
dms ipc call plugins reload <id>   # oder DMS neu starten
```

Aktivieren: DMS-Einstellungen → Plugins, dann das Widget in der Bar-Belegung
platzieren.

## Plugins

| Plugin                               | Typ                     | Zweck                                                                                                                                                                                                                                                                                                                               |
| ------------------------------------ | ----------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`aiUsage/`](aiUsage/)               | widget                  | **KI-Nutzung**: Verbrauch der KI-Abos als konzentrische Ringe (längstes Limit außen) -- Claude (Woche, 5 Stunden) und opencode Go (Monat, Woche, 5 Stunden); Popout mit Reset-Zeiten. Claude-Token lokal, per Befehl (ssh in die VM) oder fest eingetragen.                                                                         |
| [`reminder/`](reminder/)             | widget                  | **Timer** mit optionaler Notiz: Stoppuhr in der schalter-Gruppe, solange einer laeuft; Klick zeigt die laufenden Timer, gestellt wird per HUD (Mod+Alt+T): Zeit (`25`, `3h30m4s`, `14:30`, Vorgaben per Pfeiltasten), dann Notiz. systemd-User-Timer, faellig eine stehenbleibende Meldung mit Ton. Nachbau von Omarchys Reminders. |
| [`schalter/`](schalter/)             | widget                  | **Umschalter-Gruppe** in der Bar-Mitte: Wachhalten, VPN, Diktat, Bildschirmaufnahme (Auswahl als HUD auf F10), Timer und Benachrichtigungen. Aktive Icons stehen immer da, die uebrigen erscheinen beim Hovern. Ersatz fuer Omarchys `omarchy.indicators`.                                                                          |
| [`aufnahmeKachel/`](aufnahmeKachel/) | widget (Control Center) | Kachel fuer die Bildschirmaufnahme der schalter-Gruppe: Laufzeit, Klick = Auswahl/Stopp.                                                                                                                                                                                                                                            |
| [`diktatKachel/`](diktatKachel/)     | widget (Control Center) | Kachel fuers Diktat (voxtype) der schalter-Gruppe.                                                                                                                                                                                                                                                                                  |
| [`bildschirme/`](bildschirme/)       | widget                  | Bildschirmmodus umschalten wie GNOMEs Super+P: alle, nur extern, nur intern, spiegeln (ueber wl-mirror) -- dazu die DMS-Anzeigeprofile. Gedacht fuer die Anzeige-Sondertaste F7.                                                                                                                                                    |
| [`flugmodus/`](flugmodus/)           | widget                  | Flugzeug-Icon in der Bar, solange der Flugmodus laeuft -- sonst nichts; OSD beim Umschalten. Klick schaltet ihn aus.                                                                                                                                                                                                                |
| [`vpn/`](vpn/)                       | widget                  | **VPN Hub** (Id `vpnHub`): ein Icon für alle VPNs — NetworkManager-Profile und Proton VPN über die offizielle CLI; Popout mit Status, Traffic, Schaltern, Länderauswahl und Favoriten. Port von `likt0r.vpn`.                                                                                                                       |
| [`voxtype/`](voxtype/)               | widget                  | Diktat-Status in der Bar (voxtype) und als OSD: laufende Wellenform waehrend der Aufnahme, Spinner beim Transkribieren. Klick: Aufnahme an/aus, Rechtsklick: Konfiguration. Ersatz für Omarchys `Dictation.qml` und fuer voxtypes GTK4-Overlay.                                                                                     |
| [`miri/`](miri/)                     | composite               | **Fenster-Layout** für niri: Daemon schreibt `~/.config/miri/config.toml` aus den DMS-Einstellungen (Grid/Scrollen/Master pro Workspace) und lädt sie per `reload-config` neu; dazu eine Pille in der Leiste mit dem Modus des fokussierten Workspaces, Klick schaltet weiter.                                                      |

## Geplant (Portierung von Omarchy, siehe Umstiegsplan Phase 3)

Offen: `wake`. Portiert: `warthemahl` (Pilot), `scribe`, `calendar`, `vpn`.

## Entwicklung, CI und Releases

Alle Prüfungen laufen lokal genauso wie in der CI (`.github/workflows/ci.yml`):

```sh
npm ci                                            # Prettier, ESLint
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
PATH="$PWD/.venv/bin:$PATH" scripts/ci.sh all   # oder: format | lint | syntax | test | build | smoke
```

- **Format und Lint:** JavaScript, JSON, YAML und Markdown formatiert Prettier
  (`npm run format`), JavaScript prüft ESLint (`npm run lint`). Die `Model.js`
  laufen in Qts JS-Engine (V4), nicht in node: `scripts/check-qml-js.py` parst
  sie mit derselben Engine, denn manches, was node erlaubt, kennt V4 nicht
  (etwa `catch {}` ohne Variable).

- **Tests:** `node:test` je Plugin (`*/tests/*.test.js`) und übergreifend
  (`tests/`), Python-`unittest` für scribe und warthemahl -- darunter das echte
  `scribe`-CLI gegen einen lokalen Mock-Server, ganz ohne echte Schlüssel.
- **Artefakt:** `scripts/build.sh` baut `dist/dms-plugins-<version>.tar.gz`
  (alle Plugin-Verzeichnisse und `themes/`, ohne `tests/`/`tools/`) samt
  `.sha256`, reproduzierbar je Commit.
- **Smoke:** Die mit `@smoke` benannten Tests laufen auch gegen das entpackte
  Tarball (`PLUGINS_ROOT=<verzeichnis>`, siehe `scripts/ci.sh smoke`).
- **Releases:** Commits im Format [Conventional Commits](https://www.conventionalcommits.org/)
  (`feat(miri): …`, `fix(vpn): …`). release-please pflegt daraus einen
  Release-PR (Version in `version.txt`, `CHANGELOG.md`, Tags `vX.Y.Z`);
  `auto-release.yml` merged ihn, sobald `main` grün ist und 15 Minuten Ruhe
  herrscht, und `publish-release.yml` hängt Tarball und SHA256 ans GitHub-Release.
  Die Versionen in den einzelnen `plugin.json` bleiben davon unberührt.
- **Abhängigkeiten:** Renovate (`renovate.json`, Preset `likt0r/renovate-config`)
  hält Actions und die exakt gepinnten Werkzeuge in `package.json` und
  `requirements-dev.txt` aktuell. Die Plugins selbst brauchen keine npm-Pakete.

## Themes

Unter `themes/` liegen DMS-Farbthemes (ein Verzeichnis pro Theme mit
`theme.json` + Preview-SVGs). `bin/apply` verlinkt sie nach
`~/.config/DankMaterialShell/themes/`; aktiviert wird über die
DMS-Einstellungen (Theme → Colors) oder per settings.json
(`currentThemeName: "custom"`, `customThemeFile: <pfad>/theme.json`).

| Theme                                        | Beschreibung                                                                                                                                                                                                                                                                                                                                                                                      |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`themes/faktenforum/`](themes/faktenforum/) | Faktenforum-Branding (Indigo/Zinc aus dem Nuxt-UI-Frontend, Korall als Zweitakzent), dark + light. Dazu gehören die Fonts Source Sans 3 / Source Code Pro (`fontFamily`/`monoFontFamily`, Installation über das dotfiles-Repo) und ein Wallpaper (`wallpaper.jpg`, Quelle `wallpaper.svg`; setzen mit `dms ipc call wallpaper set ~/.config/DankMaterialShell/themes/faktenforum/wallpaper.jpg`). |
