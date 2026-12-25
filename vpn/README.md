# VPN Hub

Ein Bar-Icon für alle VPN-Verbindungen in DankMaterialShell: NetworkManager-
Profile (WireGuard, OpenVPN, …) und Proton VPN über die offizielle CLI. Das
Popout zeigt, was gerade verbunden ist, den Traffic des Tunnels, alle
Verbindungen mit Schalter, zuletzt benutzte und favorisierte Proton-Ziele und
eine Länderauswahl.

Herkunft: Port des Omarchy-Plugins [likt0r.vpn](https://github.com/likt0r/omarchy-vpn)
(ein Icon je Verbindung), erweitert um Proton VPN. Aufbau und Bedienung des
Popouts folgen [proton.omarchy](https://github.com/48hoursnonstop/proton-vpn-omarchy)
— nur als Vorbild, ohne Code daraus (GPL-3.0; dessen Rust-Backend gibt es nur
als Arch-Paket). Die Zuordnung Omarchy→DMS steht in `docs/omarchy-to-dms.md`
im dotfiles-Repo.

## Installation

`bin/apply` (dotfiles) verlinkt das Verzeichnis nach
`~/.config/DankMaterialShell/plugins/vpn`. Danach:

```sh
dms ipc call plugins scan
dms ipc call plugins enable vpnHub
```

und unter Leiste → Widgets **„VPN Hub“** platzieren.

**Die Plugin-Id ist `vpnHub`, nicht `vpn`.** `vpn` ist in DMS fest an das
eingebaute VPN-Widget vergeben: Ein Plugin mit dieser Id lädt zwar, in der Bar
erscheint unter `"vpn"` aber immer das eingebaute Widget.

### Proton VPN

```sh
sudo dnf install proton-vpn-cli          # aus dem Proton-Repo (protonvpn-stable-release)
protonvpn signin <benutzer>              # einmalig, interaktiv
```

Die Proton-VPN-App (Flatpak oder RPM) darf dabei nicht laufen. Läuft sie,
verweigert sich die CLI, und das Widget meldet das als Benachrichtigung.

## Bedienung

| Aktion                 | Wirkung                                                         |
| ---------------------- | --------------------------------------------------------------- |
| Linksklick aufs Icon   | Popout                                                          |
| Rechtsklick            | VPN-Panel von DMS (Profile importieren, Details)                |
| großer Knopf im Popout | trennt die angezeigte Verbindung, sonst Proton zum Standardziel |
| Schalter je Verbindung | an/aus                                                          |
| Länder: Zeile          | schnellster Server im Land (mit dem gewählten Filter)           |
| Länder: Pfeil          | Städte aufklappen; Klick auf eine Stadt verbindet dorthin       |
| Stern                  | Ziel als Favorit merken (erscheint unter „Zuletzt & Favoriten“) |

Das Icon zeigt den Zustand: ein gefülltes Schild (`shield_lock`) in der
Primärfarbe, sobald Proton VPN verbunden ist, `vpn_lock` für jede andere
VPN-Verbindung, sonst `vpn_key_off` in Grau. Während des Umschaltens pulsiert es.

Von außen, etwa per Keybind in `niri/config.kdl`:

```sh
dms ipc call vpnHub openPopout
dms ipc call vpnHub openPopoutAt 960 0 20   # an einer fremden Stelle oeffnen
dms ipc call vpnHub toggle wg_config        # NM-Profil (Name oder Anzeigename)
dms ipc call vpnHub toggle proton           # Proton an/aus, Standardziel
dms ipc call vpnHub connectTo CH            # Proton: "", "CH", "CH#42", "Zurich"
dms ipc call vpnHub disconnectProton
dms ipc call vpnHub status
```

### Popout von fremder Stelle oeffnen

Sitzt die VPN-Taste woanders -- hier in der Umschalter-Gruppe `schalter` in der
Bar-Mitte, waehrend der eigene Bar-Eintrag auf `enabled: false` steht --, dann
verankert `triggerPopout()` das Popout trotzdem an der eigenen, ausgeblendeten
Pille: es faehrt am rechten Rand herunter statt unter dem geklickten Icon.

Dafuer meldet das Plugin seine Instanz je Schirm in
`PluginService.globalVars` an (`vpnHub` / `anker:<Schirmname>`, nur im
Speicher). Wer sie dort holt, ruft

```qml
hub.popoutAnkern(globalX, globalY, breite)
```

und das Popout geht an dieser Stelle auf. `openPopoutAt` oben ist derselbe Weg
von Hand -- fuer echte Ausloeser ist der direkte Aufruf besser: kein
Prozessstart, und auf dem zweiten Monitor trifft er die dortige Instanz, waehrend
`dms ipc call` immer nur die zuerst geladene erreicht.

Nicht `connect`/`disconnect`: Diese Namen hat jedes QObject schon, und ein
`IpcHandler` mit solchen Funktionen wird nicht registriert.

## Einstellungen

Einstellungen → Plugins → VPN Hub:

| Einstellung                                                 | Schlüssel       | Bedeutung                                                |
| ----------------------------------------------------------- | --------------- | -------------------------------------------------------- |
| Proton VPN einbinden                                        | `protonEnabled` | Reiter „Länder“, Proton-Zeile, Zuletzt/Favoriten         |
| Standardziel                                                | `protonTarget`  | leer = schnellster Server, `DE`, `DE#12` oder eine Stadt |
| Kill Switch                                                 | – (Proton-CLI)  | `protonvpn config set kill-switch off\|standard`         |
| Verbindung in der Bar nennen                                | `showLabel`     | Text neben dem Icon (bei Proton das Land)                |
| je NM-Profil: im Popout zeigen, Anzeigename, eigener Befehl | `connections`   | Objekt, Schlüssel = Profilname                           |

Verbindungen werden nicht im Widget angelegt. Das Popout zeigt jedes
VPN-Profil, das NetworkManager kennt; neue importiert man über das DMS-Panel
(Rechtsklick). Zuletzt benutzte Ziele und Favoriten liegen im Plugin-State
(`~/.local/state/DankMaterialShell/plugins/vpnHub_state.json`).

### Eigener Umschaltbefehl

Ist für ein Profil ein Befehl eingetragen, ruft das Widget ihn **ohne
Argumente** auf, statt selbst zu schalten. Er entscheidet selbst, ob verbunden
oder getrennt wird. Absoluter Pfad, denn er läuft ohne Shell.

Gedacht für alles, was NetworkManager nicht weiß. Beispiel WireGuard ins
eigene Heimnetz:

- **Zuhause ist der Tunnel sinnlos.** Der Endpoint ist die öffentliche Adresse
  des eigenen Anschlusses, und die meisten Router leiten sie von innen nicht
  zurück (kein NAT-Loopback). Der Verbindungsversuch scheitert dann ohne
  Fehlermeldung.
- **Ein bestehendes Interface ist kein bestehender Tunnel.** NetworkManager
  meldet „aktiviert“, sobald das Interface steht. Ob je ein Handshake zustande
  kam, steht erst in `rx_bytes`.

```sh
#!/usr/bin/env bash
set -uo pipefail

PROFIL="mein-vpn"
IFNAME="wg-mein"
LAN="192.168.0."          # Präfix des Netzes am anderen Ende

aktiv()   { nmcli -t -f NAME connection show --active | grep -qx "$PROFIL"; }
zuhause() { ip -4 -brief addr show | grep -v "^${IFNAME}" | grep -q " ${LAN}"; }
rx()      { cat "/sys/class/net/${IFNAME}/statistics/rx_bytes" 2>/dev/null || echo 0; }

if aktiv; then
  nmcli connection down "$PROFIL" && notify-send "VPN getrennt"
  exit 0
fi

if zuhause; then
  notify-send "Schon im Zielnetz" "Tunnel nicht nötig."
  exit 0
fi

nmcli connection up "$PROFIL" || { notify-send -u critical "Verbinden fehlgeschlagen"; exit 1; }

for _ in $(seq 1 10); do
  [[ "$(rx)" -gt 0 ]] && { notify-send "VPN verbunden"; exit 0; }
  sleep 1
done
notify-send -u critical "Kein Handshake" "Interface steht, Gegenseite antwortet nicht."
```

## Wie es funktioniert

**Zustand ohne Polling.** Alles kommt aus `DMSNetworkService.vpnActive`; das
DMS-Backend schiebt Änderungen von NetworkManager. Auch Proton erscheint dort:
Die CLI legt beim Verbinden eine NM-Verbindung `ProtonVPN <Server>` an und
räumt sie beim Trennen ab. Proton wird daran erkannt (oder am Gerät `proton0`).

**Schalten.** NM-Profile über DMS, per UUID (DMS löst seine Busy-Markierung erst,
wenn die gemerkte UUID aktiv wird; mit einem Namen hinge sie bis zum Timeout).
Fehler meldet DMS als Toast, Passwörter fragt DMS ab. Proton über
`protonvpn connect|disconnect`. Deren Fehler stehen als `Error: …` in der
Ausgabe (Exit 2). Läuft die Proton-App, verweigert die CLI mit Exit 0. Deshalb
liest das Widget die Ausgabe und verlässt sich nicht auf den Exit-Code.

**Abbruch, etwa nach dem Ruhezustand.** `protonvpn connect` hinterlässt
Sperren in NetworkManager. Mit Kill Switch ist das `pvpn-killswitch` und sperrt
alles außer tun0. Ohne Kill Switch bleibt nur der IPv6-Leckschutz
`pvpn-killswitch-ipv6` mit DNS `::1` und negativer DNS-Priorität, der jede
Namensauflösung schluckt. Feste IPs laufen dann trotzdem ungeschützt raus.
Wegräumen würde die Sperren nur ein Proton-Prozess, der das Trennen mitbekommt.
Die CLI läuft nach dem Verbinden aber nicht mehr, und so bleibt die Sperre
stehen, wenn der Tunnel stirbt. Verschwindet die Proton-Verbindung, ohne dass
das Widget getrennt hat, startet es `bin/proton-recover`: Steht eine Sperre,
wartet das Skript auf eine echte Standardroute und verbindet neu mit demselben
Server. Klappt das nicht, bleibt die Sperre stehen, denn lieber offline als
ungetarnt. Proton gilt dann weiter als an, mit Warnschild (`gpp_maybe`,
Fehlerfarbe) und „Verbindung unterbrochen“, dazu kommt eine dringende
Benachrichtigung „Netz gesperrt“ mit dem Grund. Ausschalten (Schalter oder
großer Knopf) hebt die Sperre auf (`proton-recover --release`). Steht sie
danach noch, bleibt der Fehlerzustand und es gibt eine Benachrichtigung. Nach einem
Shell-Neustart erkennt `--check` den Zustand wieder. Ein `flock` verhindert,
dass mehrere Schirme gleichzeitig neu verbinden.

**Kill Switch.** Schalter in den Einstellungen. Er liest und setzt die
Einstellung der CLI (`protonvpn config list`, `protonvpn config set kill-switch
off|standard`); „permanent“ gibt es nur in der App. Ändern lässt die CLI
ihn nur bei getrennter Verbindung, solange Proton verbunden ist, ist der
Schalter deshalb gesperrt.

**CLI-Eigenheit.** `protonvpn disconnect` (CLI 1.0.5) trennt sauber, endet
danach aber still mit Exit 1, mit und ohne Kill Switch. Steht „Disconnected.“
in der Ausgabe, wertet das Widget das als Erfolg.

**Standorte.** Die Proton-Bibliothek speichert die Serverliste unter
`~/.cache/Proton/VPN/serverlist.json` (rund 20 MB, über 17 000 Server).
`bin/proton-locations` fasst sie je Land und Stadt zusammen: Server online,
mittlere Last, Secure Core/P2P/Tor. Die Ländernamen kommen auf Deutsch aus
`iso-codes`. Das Ergebnis (~30 KB) wird in `~/.cache/dms/vpn-proton-locations.json`
gecacht und nur neu gebaut, wenn sich die Serverliste ändert. Ins Netz geht der
Helfer nicht: Die Liste aktualisiert die CLI selbst bei `connect`. Länder stehen
statt als bunte Flagge als einfarbiges Kürzel-Badge in den Theme-Farben;
Protons „UK“ wird dafür zu „GB“.

**Traffic.** Alle 2 s die Zähler aus `/sys/class/net/<if>/statistics`, die
letzten 5 Minuten als Graph (Download durchgezogen, Upload gestrichelt). Das
Interface wird über die Tunnel-IP gesucht: Bei OpenVPN meldet NetworkManager
als Gerät das darunterliegende (`wlp2s0`), der Tunnel heißt `tun0`.

Gegenüber dem Omarchy-Original weggefallen: der Tooltip (DMS-Pills haben
keinen), der Mittelklick (gibt es in `PluginComponent` nicht), `Lock.js` (unter
DMS antwortet nur eine Instanz auf IPC) und das Polling per `nmcli`. Aus der
Vorlage proton.omarchy bewusst nicht übernommen: Gateways, Profile,
Split-Tunneling, Konto-, Support- und Diagnoseseiten, der Backend-Installer.

## Fehler & Log

Fehler kommen als Desktop-Benachrichtigung (Absender „Proton VPN“, bei
NM-Profilen und eigenen Umschaltbefehlen „VPN“). Sie bleiben im
Benachrichtigungszentrum. Dringend (`critical`, auch bei „Nicht stören“) ist
nur das gesperrte Netz. Fehler, die nur im Hintergrund auftreten, melden sich
einmal. Die Proton-CLI fehlt, obwohl Proton eingebunden ist? Dann kommt einmal
je Shell-Start eine Meldung. Im Popout bleiben inline: der Fehler der
Standortliste (Reiter „Länder“) und in den Einstellungen die Kill-Switch-Fehler
(auch „Proton-CLI nicht verfügbar“).

Die Benachrichtigung zeigt nur den kurzen Grund. Den vollen Befehl, den
Exit-Code und das ganze stderr schreibt das Widget ins Journal von DMS:

```sh
journalctl --user -u dms -g '\[vpnHub\]'
journalctl -t vpnhub-proton-recover     # Neuverbinden/Freigeben nach Abbruch, je Versuch
```

## Aufbau

```
plugin.json          Manifest (id vpnHub, Settings, Berechtigungen)
VpnWidget.qml        Bar-Pill, Popout (Übersicht, Länder), Schalten, Traffic, IPC
Settings.qml         Proton, Anzeige, Einstellungen je NM-Profil
Model.js             alles Reine: Zustand, Zeilen, Proton-Ziele, CLI-Fehler, Traffic
bin/proton-locations Serverliste → Länder/Städte (Python, nur Standardbibliothek)
tests/               node --test (ruft auch den Helfer mit einer Test-Serverliste auf)
```

## Tests

```sh
node --test tests/model.test.js
```

## Lizenz

MIT, siehe [LICENSE](LICENSE).
