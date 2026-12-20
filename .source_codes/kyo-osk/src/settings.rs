//! User settings, from `~/.config/kyo-osk/settings` (written by the shell's
//! settings page). One `key = value` per line:
//!
//! - `split = true|false`: two halves in landscape (default false)
//! - `number_row = true|false`: digits above the letters (default false)
//! - `size = small|normal|large`: keyboard height (default normal)
//! - `sound = true|false`: a click on every key press (default true)

use std::path::{Path, PathBuf};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Settings {
    pub split: bool,
    pub number_row: bool,
    /// Keyboard height factor.
    pub size: f32,
    /// Click on key presses.
    pub sound: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Settings { split: false, number_row: false, size: 1.0, sound: true }
    }
}

impl Settings {
    pub fn path(home: &Path) -> PathBuf {
        home.join(".config/kyo-osk/settings")
    }

    pub fn load(path: &Path) -> Settings {
        std::fs::read_to_string(path).map(|t| Settings::parse(&t)).unwrap_or_default()
    }

    pub fn parse(text: &str) -> Settings {
        let mut s = Settings::default();
        for line in text.lines() {
            let Some((k, v)) = line.split_once('=') else { continue };
            let (k, v) = (k.trim(), v.trim());
            let flag = match v {
                "true" => Some(true),
                "false" => Some(false),
                _ => None,
            };
            match (k, flag, v) {
                ("split", Some(b), _) => s.split = b,
                ("number_row", Some(b), _) => s.number_row = b,
                ("sound", Some(b), _) => s.sound = b,
                ("size", _, "small") => s.size = 0.85,
                ("size", _, "normal") => s.size = 1.0,
                ("size", _, "large") => s.size = 1.15,
                _ => {}
            }
        }
        s
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_file_gives_defaults() {
        let s = Settings::load(Path::new("/nonexistent/kyo-osk/settings"));
        assert_eq!(s, Settings { split: false, number_row: false, size: 1.0, sound: true });
    }

    #[test]
    fn values_are_read() {
        let s = Settings::parse("split = true\nnumber_row=true\nsize = large\nsound = false\n");
        assert_eq!(s, Settings { split: true, number_row: true, size: 1.15, sound: false });
        assert_eq!(Settings::parse("size = small").size, 0.85);
    }

    #[test]
    fn bad_lines_are_ignored() {
        let s = Settings::parse("# comment\nsplit = maybe\nsize = huge\nnonsense\nnumber_row = true");
        assert_eq!(s, Settings { split: false, number_row: true, size: 1.0, sound: true });
    }
}
