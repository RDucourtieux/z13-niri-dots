//! Commands over the Unix socket, and the state files other tools read.

use crate::visibility::Event;
use std::path::{Path, PathBuf};

pub const SOCKET: &str = "kyo-osk.sock";
pub const VISIBLE_FILE: &str = "osk-visible";
pub const HEIGHT_FILE: &str = "kyo-osk-height";
/// Our pid while running: touchd trusts the height file only if it is alive.
pub const PID_FILE: &str = "kyo-osk.pid";
/// touchd's pid while running: it reports one-finger taps with `tap`.
pub const TOUCHD_PID_FILE: &str = "touchd.pid";

/// One command line: `show`, `hide`, `toggle`, `tablet on`, `tablet off`, `tap`.
pub fn parse(line: &str) -> Option<Event> {
    let words: Vec<&str> = line.split_whitespace().collect();
    match words.as_slice() {
        ["show"] => Some(Event::Show),
        ["hide"] => Some(Event::Hide),
        ["toggle"] => Some(Event::Toggle),
        ["tablet", "on"] => Some(Event::Tablet(true)),
        ["tablet", "off"] => Some(Event::Tablet(false)),
        ["tap"] => Some(Event::Tap),
        _ => None,
    }
}

/// `osk-visible` = on/off ("on screen right now"), `kyo-osk-height` = the
/// visible height in logical px, 0 when hidden. Written in place, not by
/// rename: the shell watches the file itself and would lose a replaced one.
pub fn write_state(dir: &Path, visible: bool, height: u32) {
    let put = |name: &str, text: &str| {
        if let Err(e) = std::fs::write(dir.join(name), text) {
            log::warn!("{name}: {e}");
        }
    };
    put(VISIBLE_FILE, if visible { "on" } else { "off" });
    put(HEIGHT_FILE, &if visible { height } else { 0 }.to_string());
}

/// Whether a live touchd reports taps (its pid file names a running touchd.py).
pub fn taps_reported(dir: &Path) -> bool {
    let Some(pid) = std::fs::read_to_string(dir.join(TOUCHD_PID_FILE)).ok().and_then(|p| p.trim().parse::<u32>().ok()) else {
        return false;
    };
    std::fs::read(format!("/proc/{pid}/cmdline"))
        .is_ok_and(|c| c.split(|b| *b == 0).any(|arg| arg.ends_with(b"touchd.py")))
}

/// `$XDG_RUNTIME_DIR`, or `/tmp` when unset.
pub fn runtime_dir() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(|| "/tmp".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_commands() {
        assert_eq!(parse("tablet on"), Some(Event::Tablet(true)));
        assert_eq!(parse("tablet off\n"), Some(Event::Tablet(false)));
        assert_eq!(parse("toggle\n"), Some(Event::Toggle));
        assert_eq!(parse(" show "), Some(Event::Show));
        assert_eq!(parse("hide"), Some(Event::Hide));
        assert_eq!(parse("tap\n"), Some(Event::Tap));
        assert_eq!(parse("nope"), None);
        assert_eq!(parse("tablet"), None);
        assert_eq!(parse(""), None);
    }

    #[test]
    fn state_files_are_written() {
        let d = std::env::temp_dir().join(format!("kyo-osk-state-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let read = |f: &str| std::fs::read_to_string(d.join(f)).unwrap();
        write_state(&d, true, 355);
        assert_eq!((read(VISIBLE_FILE), read(HEIGHT_FILE)), ("on".into(), "355".into()));
        write_state(&d, false, 355);
        assert_eq!((read(VISIBLE_FILE), read(HEIGHT_FILE)), ("off".into(), "0".into()));
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn taps_are_reported_only_by_a_live_touchd() {
        use std::os::unix::process::CommandExt;
        let d = std::env::temp_dir().join(format!("kyo-osk-taps-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        assert!(!taps_reported(&d), "no pid file");
        std::fs::write(d.join(TOUCHD_PID_FILE), std::process::id().to_string()).unwrap();
        assert!(!taps_reported(&d), "a pid that is not touchd");
        let mut child = std::process::Command::new("sleep").arg0("touchd.py").arg("5").spawn().unwrap();
        std::fs::write(d.join(TOUCHD_PID_FILE), child.id().to_string()).unwrap();
        // right after the fork the child still has our command line, until it execs
        let start = std::time::Instant::now();
        while !taps_reported(&d) && start.elapsed() < std::time::Duration::from_secs(2) {
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        assert!(taps_reported(&d));
        child.kill().unwrap();
        child.wait().unwrap();
        assert!(!taps_reported(&d), "a dead touchd");
        std::fs::remove_dir_all(&d).unwrap();
    }
}
