# miri (Fenster-Layout)

Daemon und Leisten-Anzeige für den Fenstermanager
[miri](https://github.com/likt0r/miri) unter niri. Das Plugin stellt das
Kachel-Layout (`grid`, `scroll` oder `master`) je Workspace ein und zeigt den
Modus des fokussierten Workspaces in der Leiste.

## Was es macht

- **Einstellungen**: Grid-Größe (`maxRows`, `maxColumns`), Füllreihenfolge,
  Richtung, Platz neuer Fenster, Verhalten bei vollen Spalten, Startmodus
  neuer Workspaces, die Modus-Schleife (`modeCycle`) und der Master-Stack.
  Dazu lassen sich pro Monitor abweichende Werte eintragen — eindeutig über
  Hersteller, Modell und Seriennummer (unabhängig vom Anschluss-Port) oder
  über Auflösung und Bildschirmdiagonale.
- **Leisten-Pille**: Icon und kurzer Text für den aktuellen Modus des
  fokussierten Workspaces (`Grid`, `Scrollen`, `Master`); ohne Workspace bzw.
  solange miri nicht läuft steht dort ein gedimmtes `grid_off` mit `–`. Ein
  Linksklick schaltet den Workspace per
  `miri action cycle-focused-workspace-mode` in den nächsten Modus aus
  `modeCycle`.
- **Daemon**: schreibt die Einstellungen als
  `~/.config/miri/config.toml` und ruft danach
  `miri action reload-config` auf.

**Achtung:** DMS besitzt `~/.config/miri/config.toml`. Die Datei wird bei
jeder Änderung in den Plugin-Einstellungen (und beim Start des Plugins) neu
erzeugt; von Hand hineingeschriebene Änderungen werden dabei überschrieben.
Eigene Anpassungen also in den DMS-Einstellungen des Plugins vornehmen.

## Voraussetzungen

- [miri](https://github.com/likt0r/miri) im `PATH` mit `action reload-config`,
  `action cycle-focused-workspace-mode` und
  `get focused-workspace-mode --watch`.
- niri als Compositor (die Einstellungen sind für das Layout von niri
  gedacht).

Fehlt `miri`, blockiert die Startprüfung des Plugins die Aktivierung mit einer
entsprechenden Meldung.

## Aktivieren

Das Verzeichnis `miri/` nach `~/.config/DankMaterialShell/plugins/` verlinken
(siehe [bin/apply im dotfiles-Repo](../README.md)) bzw. in DMS unter
Einstellungen → Plugins aktivieren. Die Pille ist optional: Wer sie will,
fügt sie unter Einstellungen → Leisten-Widgets hinzu bzw. schaltet sie dort
an und aus. Die Einstellungen und das Schreiben der Config laufen auch ohne
Pille.
