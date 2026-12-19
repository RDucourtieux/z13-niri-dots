// Manual harness: qs -p ~/.config/quickshell/tests/niri-service
// Logs NiriService state on every change.
import QtQuick
import Quickshell
import "lib" as Lib

ShellRoot {
    Connections {
        target: Lib.NiriService
        function onRevisionChanged() {
            const out = Lib.NiriService.focusedOutput
            console.log("niri-test focusedOutput=" + out
                + " activeIdx=" + Lib.NiriService.activeIdx(out)
                + " windows=" + Lib.NiriService.toplevelCount
                + " title=" + Lib.NiriService.focusedTitle)
        }
    }
}
