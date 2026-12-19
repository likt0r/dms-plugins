import QtQuick
import qs.Common

// Ohne miri kann das Plugin weder die Konfiguration schreiben noch den Modus
// des fokussierten Workspaces anzeigen.
QtObject {
    function check(done) {
        Proc.runCommand("miri.depCheck", ["sh", "-c", "command -v miri"], (stdout, exitCode) => {
            if (exitCode === 0) {
                done(null)
                return
            }
            done({
                "title": "miri fehlt",
                "details": "Das Plugin steuert miri (github.com/likt0r/miri) an. "
                    + "Bitte miri installieren und das Plugin neu aktivieren."
            })
        })
    }
}
