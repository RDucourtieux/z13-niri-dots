//! The keymap of the virtual keyboard used as a fallback.
//!
//! Every character gets its own keycode with a Unicode keysym, so no modifier is
//! ever needed to type it; special keys (arrows, Tab, Ctrl...) get fixed codes.
//! Codes returned are evdev codes (xkb code - 8), as virtual-keyboard-v1 wants.

use crate::layout::Special;
use std::collections::HashMap;
use std::fmt::Write;

/// Depressed-modifiers mask for Control ("complete" compat: Control is mod 2).
pub const CTRL_MASK: u32 = 4;

const SPECIALS: [(Special, &str); 9] = [
    (Special::Backspace, "BackSpace"),
    (Special::Enter, "Return"),
    (Special::Tab, "Tab"),
    (Special::Esc, "Escape"),
    (Special::Left, "Left"),
    (Special::Right, "Right"),
    (Special::Up, "Up"),
    (Special::Down, "Down"),
    (Special::Ctrl, "Control_L"),
];
/// First xkb keycode used (xkb keycodes start at 8; 9 = evdev 1).
const FIRST: u32 = 9;

#[derive(Clone, Debug)]
pub struct Keymap {
    pub text: String,
    chars: HashMap<char, u32>,
    specials: HashMap<Special, u32>,
}

impl Keymap {
    pub fn build(chars: &[char]) -> Keymap {
        let mut codes = String::new();
        let mut symbols = String::new();
        let mut specials = HashMap::new();
        let mut map = HashMap::new();
        let mut xkb = FIRST;
        let mut ctrl = 0;
        for (s, sym) in SPECIALS {
            let _ = writeln!(codes, "<K{xkb}> = {xkb};");
            let _ = writeln!(symbols, "key <K{xkb}> {{ [ {sym} ] }};");
            if s == Special::Ctrl {
                ctrl = xkb;
            }
            specials.insert(s, xkb - 8);
            xkb += 1;
        }
        let mut seen = chars.to_vec();
        seen.sort_unstable();
        seen.dedup();
        for c in seen {
            if xkb > 255 {
                log::warn!("keymap full, {c:?} left out");
                break;
            }
            let _ = writeln!(codes, "<K{xkb}> = {xkb};");
            let _ = writeln!(symbols, "key <K{xkb}> {{ [ U{:04X} ] }};", c as u32);
            map.insert(c, xkb - 8);
            xkb += 1;
        }
        let text = format!(
            "xkb_keymap {{\nxkb_keycodes \"kyo-osk\" {{\nminimum = 8;\nmaximum = 255;\n{codes}}};\n\
             xkb_types \"kyo-osk\" {{ include \"complete\" }};\n\
             xkb_compatibility \"kyo-osk\" {{ include \"complete\" }};\n\
             xkb_symbols \"kyo-osk\" {{\n{symbols}modifier_map Control {{ <K{ctrl}> }};\n}};\n}};\n"
        );
        Keymap { text, chars: map, specials }
    }

    pub fn code_for_char(&self, c: char) -> Option<u32> {
        self.chars.get(&c).copied()
    }

    pub fn code_for(&self, s: Special) -> Option<u32> {
        self.specials.get(&s).copied()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::layout::{all_chars, Special};

    #[test]
    fn keymap_has_a_code_per_char_and_specials() {
        let k = Keymap::build(&['a', 'é', 'A']);
        assert!(k.code_for_char('é').is_some());
        assert!(k.code_for(Special::Backspace).is_some());
        assert!(k.text.contains("xkb_symbols"));
        assert_ne!(k.code_for_char('a'), k.code_for_char('A'));
        assert_eq!(k.code_for_char('z'), None);
    }

    #[test]
    fn chars_use_unicode_keysyms_on_their_own_keycode() {
        let k = Keymap::build(&['é']);
        let code = k.code_for_char('é').unwrap();
        assert!(k.text.contains(&format!("<K{}> = {};", code + 8, code + 8)));
        assert!(k.text.contains(&format!("key <K{}> {{ [ U00E9 ] }};", code + 8)));
    }

    #[test]
    fn ctrl_key_is_mapped_to_the_control_modifier() {
        let k = Keymap::build(&[]);
        let c = k.code_for(Special::Ctrl).unwrap();
        assert!(k.text.contains(&format!("modifier_map Control {{ <K{}> }};", c + 8)));
    }

    #[test]
    fn every_layout_char_fits_in_the_keymap() {
        let cs = all_chars();
        let k = Keymap::build(&cs);
        for c in cs {
            let code = k.code_for_char(c).unwrap();
            assert!(code + 8 <= 255, "{c} -> {code}");
        }
    }
}
