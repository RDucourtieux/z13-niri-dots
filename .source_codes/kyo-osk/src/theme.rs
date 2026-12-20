//! Colours of the keyboard, read from the lock screen's palette file.

use std::path::Path;
use tiny_skia::Color;

#[derive(Clone, Debug, PartialEq)]
pub struct Theme {
    pub surface: Color,
    pub item: Color,
    pub ink: Color,
    pub ink_soft: Color,
    pub ink_faint: Color,
    pub accent: Color,
    pub on_accent: Color,
}

impl Theme {
    /// Reads the palette; any missing, unreadable or malformed entry keeps
    /// its built-in colour.
    pub fn load(path: &Path) -> Theme {
        let mut t = Theme::default();
        let Some(v) = std::fs::read_to_string(path)
            .ok()
            .and_then(|s| serde_json::from_str::<serde_json::Value>(&s).ok())
        else {
            return t;
        };
        let get = |key: &str, slot: &mut Color| {
            if let Some(c) = v.get(key).and_then(|x| x.as_str()).and_then(hex) {
                *slot = c;
            }
        };
        get("surface", &mut t.surface);
        get("item", &mut t.item);
        get("ink", &mut t.ink);
        get("inkSoft", &mut t.ink_soft);
        get("inkFaint", &mut t.ink_faint);
        get("accent", &mut t.accent);
        get("onAccent", &mut t.on_accent);
        t
    }
}

impl Default for Theme {
    fn default() -> Self {
        let c = |s| hex(s).unwrap();
        Theme {
            surface: c("#151218"),
            item: c("#2c292f"),
            ink: c("#e7e0e8"),
            ink_soft: c("#e7e0e8"),
            ink_faint: c("#cbc4cf"),
            accent: c("#d3bcfd"),
            on_accent: c("#38265c"),
        }
    }
}

/// `#rrggbb` or `#aarrggbb` (Qt order) to a colour.
fn hex(s: &str) -> Option<Color> {
    let h = s.strip_prefix('#')?;
    if !h.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let n = u32::from_str_radix(h, 16).ok()?;
    let (a, rgb) = match h.len() {
        6 => (255, n),
        8 => ((n >> 24) as u8, n & 0xff_ffff),
        _ => return None,
    };
    Some(Color::from_rgba8((rgb >> 16) as u8, (rgb >> 8) as u8, rgb as u8, a))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp(name: &str, text: &str) -> std::path::PathBuf {
        let p = std::env::temp_dir().join(format!("kyo-osk-test-{}-{name}", std::process::id()));
        std::fs::write(&p, text).unwrap();
        p
    }

    #[test]
    fn missing_or_bad_palette_uses_defaults() {
        assert_eq!(Theme::load(Path::new("/nonexistent/palette.json")), Theme::default());
        let bad = tmp("bad", "{not json");
        assert_eq!(Theme::load(&bad), Theme::default());
        let wrong = tmp("wrong", r##"{"accent": 12, "ink": "#zzzzzz"}"##);
        assert_eq!(Theme::load(&wrong), Theme::default());
    }

    #[test]
    fn palette_colours_are_read() {
        let p = tmp("good", r##"{"accent":"#ff0000","surface":"#000000"}"##);
        let t = Theme::load(&p);
        assert_eq!(t.accent, Color::from_rgba8(255, 0, 0, 255));
        assert_eq!(t.surface, Color::from_rgba8(0, 0, 0, 255));
        assert_eq!(t.ink, Theme::default().ink);
    }

    #[test]
    fn defaults_match_the_current_palette() {
        assert_eq!(Theme::default().accent, Color::from_rgba8(0xd3, 0xbc, 0xfd, 255));
        assert_eq!(Theme::default().item, Color::from_rgba8(0x2c, 0x29, 0x2f, 255));
    }
}
