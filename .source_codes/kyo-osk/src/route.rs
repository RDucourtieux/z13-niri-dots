//! Where each action goes: the input method when a text field speaks it, the
//! virtual keyboard otherwise (and always for keys like arrows, Tab or Ctrl+x).

use crate::gesture::Action;
pub use crate::keymap::{Keymap, CTRL_MASK};
use crate::layout::Special;

/// What the Wayland side can do with text and keys.
pub trait Sink {
    /// input-method commit_string
    fn commit(&mut self, text: &str);
    /// input-method delete_surrounding_text(n, 0)
    fn delete_before(&mut self, n: u32);
    /// virtual-keyboard press + release of an evdev code
    fn key(&mut self, code: u32);
    /// virtual-keyboard modifiers(depressed, 0, 0, 0)
    fn modifiers(&mut self, depressed: u32);
}

#[derive(Debug, Default)]
pub struct Router {
    im_active: bool,
    ctrl: bool,
}

impl Router {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn set_im_active(&mut self, on: bool) {
        self.im_active = on;
    }

    /// Ignores keys that only change the keyboard itself (Shift, pages, ▾, ⋯):
    /// main.rs handles those.
    pub fn handle(&mut self, a: &Action, km: &Keymap, sink: &mut dyn Sink) {
        match a {
            Action::Text(t) if self.im_active && !self.ctrl => sink.commit(t),
            Action::Text(t) => {
                for c in t.chars() {
                    match km.code_for_char(c) {
                        Some(code) => self.press(code, sink),
                        None => log::warn!("no key for {c:?}"),
                    }
                }
            }
            Action::Backspace if self.im_active => sink.delete_before(1),
            Action::Backspace => self.special(Special::Backspace, km, sink),
            Action::DeleteWord => {
                self.ctrl = true;
                self.special(Special::Backspace, km, sink);
            }
            Action::Cursor(n) => {
                let s = if *n < 0 { Special::Left } else { Special::Right };
                for _ in 0..n.unsigned_abs() {
                    self.special(s, km, sink);
                }
            }
            Action::Special(Special::Ctrl) => self.ctrl = !self.ctrl,
            Action::Special(
                s @ (Special::Enter | Special::Tab | Special::Esc | Special::Left | Special::Right | Special::Up | Special::Down),
            ) => self.special(*s, km, sink),
            Action::Special(_) | Action::Hide => {}
        }
    }

    /// Ctrl is latched for the next key.
    pub fn ctrl(&self) -> bool {
        self.ctrl
    }

    pub fn release_all(&mut self, sink: &mut dyn Sink) {
        if self.ctrl {
            self.ctrl = false;
            sink.modifiers(0);
        }
    }

    fn special(&mut self, s: Special, km: &Keymap, sink: &mut dyn Sink) {
        if let Some(code) = km.code_for(s) {
            self.press(code, sink);
        }
    }

    /// One key, with Ctrl around it when latched (then Ctrl is released).
    fn press(&mut self, code: u32, sink: &mut dyn Sink) {
        if self.ctrl {
            sink.modifiers(CTRL_MASK);
            sink.key(code);
            sink.modifiers(0);
            self.ctrl = false;
        } else {
            sink.key(code);
        }
    }
}

/// Bytes to delete before and after the cursor for one Backspace that removes
/// `n` characters, or the selection when there is one (input-method-v2 lengths
/// are bytes). None when the text cannot be trusted: the caller then sends a
/// plain BackSpace key and lets the app decide.
pub fn delete_range(text: &str, cursor: u32, anchor: u32, n: u32) -> Option<(u32, u32)> {
    let (c, a) = (cursor as usize, anchor as usize);
    if c > text.len() || a > text.len() || !text.is_char_boundary(c) || !text.is_char_boundary(a) {
        return None;
    }
    if a != c {
        return Some(if a < c { ((c - a) as u32, 0) } else { (0, (a - c) as u32) });
    }
    let bytes: usize = text[..c].chars().rev().take(n as usize).map(char::len_utf8).sum();
    (bytes > 0).then_some((bytes as u32, 0))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::gesture::Action;
    use crate::layout::Special;

    #[derive(Default)]
    struct FakeSink(Vec<String>);

    impl Sink for FakeSink {
        fn commit(&mut self, text: &str) {
            self.0.push(format!("commit {text}"));
        }
        fn delete_before(&mut self, n: u32) {
            self.0.push(format!("delete {n}"));
        }
        fn key(&mut self, code: u32) {
            self.0.push(format!("key {code}"));
        }
        fn modifiers(&mut self, depressed: u32) {
            self.0.push(format!("mods {depressed}"));
        }
    }

    fn km() -> Keymap {
        Keymap::build(&['c', 'd', 'é'])
    }

    fn key(c: char) -> String {
        format!("key {}", km().code_for_char(c).unwrap())
    }

    fn special(s: Special) -> String {
        format!("key {}", km().code_for(s).unwrap())
    }

    fn run(im: bool, actions: &[Action]) -> Vec<String> {
        let (k, mut sink, mut r) = (km(), FakeSink::default(), Router::new());
        r.set_im_active(im);
        for a in actions {
            r.handle(a, &k, &mut sink);
        }
        sink.0
    }

    #[test]
    fn routes_to_input_method_when_active() {
        assert_eq!(run(true, &[Action::Text("é".into())]), vec!["commit é"]);
    }

    #[test]
    fn routes_to_virtual_keyboard_when_im_inactive() {
        assert_eq!(run(false, &[Action::Text("é".into())]), vec![key('é')]);
    }

    #[test]
    fn backspace_uses_delete_surrounding_when_active() {
        assert_eq!(run(true, &[Action::Backspace]), vec!["delete 1"]);
        assert_eq!(run(false, &[Action::Backspace]), vec![special(Special::Backspace)]);
    }

    #[test]
    fn delete_word_is_ctrl_backspace() {
        let want = vec![format!("mods {CTRL_MASK}"), special(Special::Backspace), "mods 0".into()];
        assert_eq!(run(true, &[Action::DeleteWord]), want);
    }

    #[test]
    fn cursor_steps_are_arrow_keys() {
        assert_eq!(run(true, &[Action::Cursor(-1), Action::Cursor(1)]), vec![special(Special::Left), special(Special::Right)]);
    }

    #[test]
    fn ctrl_applies_to_next_key_only() {
        let got = run(true, &[Action::Special(Special::Ctrl), Action::Text("c".into()), Action::Text("d".into())]);
        assert_eq!(got, vec![format!("mods {CTRL_MASK}"), key('c'), "mods 0".into(), "commit d".into()]);
    }

    #[test]
    fn ctrl_twice_unlatches() {
        let got = run(true, &[Action::Special(Special::Ctrl), Action::Special(Special::Ctrl), Action::Text("c".into())]);
        assert_eq!(got, vec!["commit c"]);
    }

    #[test]
    fn hide_releases_latched_modifiers() {
        let (k, mut sink, mut r) = (km(), FakeSink::default(), Router::new());
        r.set_im_active(true);
        r.handle(&Action::Special(Special::Ctrl), &k, &mut sink);
        r.release_all(&mut sink);
        r.handle(&Action::Text("d".into()), &k, &mut sink);
        assert_eq!(sink.0, vec!["mods 0", "commit d"]);
    }

    #[test]
    fn keyboard_state_keys_send_nothing() {
        for s in [Special::Shift, Special::ExtraRow, Special::Hide, Special::Page(crate::layout::PageId::Sym)] {
            assert!(run(true, &[Action::Special(s)]).is_empty(), "{s:?}");
        }
    }

    #[test]
    fn ctrl_latch_is_reported() {
        let (k, mut sink, mut r) = (km(), FakeSink::default(), Router::new());
        assert!(!r.ctrl());
        r.handle(&Action::Special(Special::Ctrl), &k, &mut sink);
        assert!(r.ctrl());
        r.handle(&Action::Text("c".into()), &k, &mut sink);
        assert!(!r.ctrl());
    }

    #[test]
    fn delete_range_counts_bytes_before_the_cursor() {
        // "hé|llo": é is 2 bytes
        assert_eq!(delete_range("héllo", 3, 3, 1), Some((2, 0)));
        assert_eq!(delete_range("héllo", 3, 3, 2), Some((3, 0)));
        // fewer characters than asked
        assert_eq!(delete_range("a", 1, 1, 3), Some((1, 0)));
    }

    #[test]
    fn delete_range_removes_a_selection() {
        assert_eq!(delete_range("hello world", 11, 6, 1), Some((5, 0)));
        assert_eq!(delete_range("hello world", 6, 11, 1), Some((0, 5)));
    }

    #[test]
    fn delete_range_refuses_what_it_cannot_trust() {
        assert_eq!(delete_range("abc", 0, 0, 1), None); // nothing before the cursor
        assert_eq!(delete_range("é", 1, 1, 1), None); // cursor inside a character
        assert_eq!(delete_range("abc", 9, 9, 1), None); // cursor past the end
        assert_eq!(delete_range("abc", 2, 9, 1), None); // anchor past the end
    }
}
