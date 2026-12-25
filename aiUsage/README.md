# KI-Nutzung (aiUsage)

Zeigt den Verbrauch der KI-Abos als konzentrische Ringe in der Bar, ein
Ringstapel je Anbieter. Außen steht das längste Limit, innen das kürzeste:

| Anbieter           | Ringe (außen → innen)   | Nur im Popout                                                           |
| ------------------ | ----------------------- | ----------------------------------------------------------------------- |
| Claude (Anthropic) | Woche, 5 Stunden        | Wochenlimits einzelner Modelle (z. B. „Woche · Fable“), Zusatz-Guthaben |
| opencode Go        | Monat, Woche, 5 Stunden | –                                                                       |

Jeder Ring hat eine eigene Farbe (Einstellungen, Standard: Theme-Farbe des
Anbieters). Dieselbe Farbe hat der Balken im Popout. Ab 75 % wird ein Ring
orange, ab 90 % rot (abschaltbar). Ist das Reset-Datum vorbei, zählt das
Fenster als leer, auch wenn die letzte Antwort älter ist.

- **Klick:** Popout mit Prozent, Balken und Reset-Zeit („in 4 h 48 min · 15:40“)
  je Limit, dazu Tarif und Alter der Daten.
- **Rechtsklick:** sofort neu abfragen.
- **IPC:** `dms ipc call aiUsage refresh|status|open`.

## Woher die Zahlen kommen

`bin/ai-usage <anbieter>` fragt ab und gibt JSON aus (immer Exit 0, Fehler im
Feld `error`). Zugangsdaten bekommt das Skript nur über Umgebungsvariablen,
nie als Argument, damit sie nicht in `ps` stehen. Was daraus Ring und Zeile
wird, entscheidet `Model.js`.

**Claude:** `GET https://api.anthropic.com/api/oauth/usage` mit dem
OAuth-Token des Abos (Header `anthropic-beta: oauth-2025-04-20`). Dasselbe
fragt Claude Code für `/usage` ab. Ein API-Key (`sk-ant-api…`) reicht nicht.
Der Token lebt rund 8 Stunden, Claude Code erneuert ihn. Das Plugin erneuert
ihn absichtlich nicht selbst: Der Refresh-Token rotiert, ein fremder Refresh
würde Claude Code abmelden. Drei Quellen stehen zur Wahl:

1. **Claude Code auf diesem Rechner:** `~/.claude/.credentials.json`.
2. **Befehl:** dessen Ausgabe ist die credentials-JSON, etwa
   `ssh -o BatchMode=yes devvm cat .claude/.credentials.json`. Claude Code
   muss dann nur in der VM laufen, auf dem Rechner mit der Bar nicht. Ist die
   VM aus, bleiben die letzten Werte stehen, mit Hinweis.
3. **Token eintragen:** ein fester `sk-ant-oat…`. Ob ein Langzeit-Token aus
   `claude setup-token` für diese Abfrage reicht, ist nicht geprüft (er hat
   wohl nur den Scope `user:inference`).

**opencode Go:** `GET https://opencode.ai/zen/go/v1/usage` mit dem API-Key
des Workspaces, in dem Go gebucht ist (Endpunkt aus opencode PR #16513).
401 heißt Key falsch, 403 kein Go-Abo. Antwort
`{"usage": {"rolling"|"weekly"|"monthly": {status, percent, resetsAt}}}`.
Die ältere Form mit `rollingUsage.usagePercent`/`resetInSec` wird ebenfalls
verstanden, `status: "rate-limited"` zählt als 100 %. Ohne Key in den
Einstellungen sucht das Skript in `OPENCODE_GO_API_KEY`/`OPENCODE_API_KEY`
und in einer lokalen opencode-Anmeldung (`opencode.db`, `auth.json`).

## Einstellungen

Claude an/aus und die Quelle, opencode Go an/aus und der Key (verdecktes
Feld), je Ring eine Farbe (`colorAnthropicWeek`, `colorOpencodeGo5h`, …; leer
= Theme), Größe der Ringe (40–100 % der Icon-Größe, Standard 80 %),
Warnfarben an/aus, Abfrageabstand (Standard 5 min, bei Fehlern verdoppelt bis
1 h), Text neben den Ringen (keiner oder höchster Wert in %). Neu abgefragt
wird nur, wenn sich Anbieter oder Zugangsdaten ändern. Die Keys stehen im
Klartext in `~/.config/DankMaterialShell/plugin_settings.json`, wie alle
Plugin-Einstellungen.

## Aufbau

- `AiUsageWidget.qml`: Bar-Pille, Popout, Abruf, IPC. Je Bildschirm läuft
  eine Instanz. Der Zustand liegt in `PluginService.globalVars` unter
  `aiUsage`, damit nur eine davon abfragt. Die letzte Antwort liegt im
  Plugin-State, so sind die Ringe nach einem Neustart sofort da.
- `Model.js`: reine Logik, getestet mit `node --test tests/model.test.js`.
- `Settings.qml`, `SecretSetting.qml`, `RingColorSetting.qml`:
  Einstellungen. `SecretSetting` ist ein StringSetting mit Passwortfeld,
  `RingColorSetting` ein Farbfeld mit Knopf zurück zur Theme-Farbe (DMS'
  ColorSetting kann nicht zurück).

Anregungen kamen von den DMS-Plugins
[agneswd/dms-ai-quotas](https://github.com/agneswd/dms-ai-quotas) und
[bogdan-velicu/DankClaudeUsage](https://github.com/bogdan-velicu/DankClaudeUsage)
sowie von CodexBar und Omarchys Agent-Usage-Skripten. Code ist daraus keiner
übernommen.
