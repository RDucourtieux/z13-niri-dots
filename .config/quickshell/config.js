.pragma library

// hardcoding just for now.
// empty falls back to the profile.jpg bundled next to shell.qml
var PROFILE_IMG = ""
var PROFILE_NAME = ""   // empty falls back to $USER

var TOP_GAP = 50
var RIGHT_GAP = 10
var PANEL_W = 340
var PANEL_H = 600

// Events
var EVENTS_CMD = "khal list now 1h --json title --json start-time 2>/dev/null || echo '[]'"

// Screenshot
// The hub closes first: the short sleep keeps it out of the shot
var SNAP_CMD = "sleep 0.5; ~/.config/hypr/screenshots/captureScreen.sh"
var SNAP_AREA_CMD = "sleep 0.5; ~/.config/hypr/screenshots/captureArea.sh"