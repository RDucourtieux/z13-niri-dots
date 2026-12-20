//! When the keyboard is on screen.
//!
//! - `Activate` (a text field got focus) shows it in tablet mode, unless the user
//!   dismissed it for this field. When touchd reports taps (`set_taps`), only a
//!   field that took the focus right after a tap (`TAP_WINDOW_MS`) shows it: a
//!   field an app focused by itself (autofocus) waits until the user taps
//!   again, and that tap shows the keyboard if the field still has the focus
//!   `CONFIRM_MS` later (a tap elsewhere usually takes the focus away).
//! - `Deactivate` hides it, unless it was shown by hand; it also ends a dismissal.
//! - `Hide` (swipe down, ▾, IPC) hides it until the next field, a tap or a manual show.
//! - `Show` / `Toggle` work in any mode. `Tablet(false)` (keyboard attached) hides it;
//!   `Tablet(true)` (keyboard detached) shows it if a text field has the focus, since
//!   that field will send no new activation.
//!
//! Times are milliseconds on any clock that only goes forward.

/// A field that takes the focus this soon after a tap was focused by that tap.
pub const TAP_WINDOW_MS: u64 = 200;
/// A tap while a field waits shows the keyboard if the field still has the focus this much later.
pub const CONFIRM_MS: u64 = 150;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event {
    Activate,
    Deactivate,
    Show,
    Hide,
    Toggle,
    Tablet(bool),
    /// A one-finger tap outside the keyboard (from touchd).
    Tap,
}

#[derive(Debug)]
pub struct Visibility {
    tablet: bool,
    visible: bool,
    dismissed: bool,
    manual: bool,
    /// A text field has the focus (between Activate and Deactivate).
    active: bool,
    /// Taps are reported, so autofocus can be told from a tap.
    taps: bool,
    last_tap: Option<u64>,
    /// When a tap on a waiting field shows the keyboard.
    confirm_at: Option<u64>,
}

impl Visibility {
    pub fn new(tablet: bool) -> Self {
        Self {
            tablet,
            visible: false,
            dismissed: false,
            manual: false,
            active: false,
            taps: false,
            last_tap: None,
            confirm_at: None,
        }
    }

    pub fn visible(&self) -> bool {
        self.visible
    }

    /// Whether taps are reported (touchd is running).
    pub fn set_taps(&mut self, on: bool) {
        self.taps = on;
    }

    /// Time of the next `tick` that may change something.
    pub fn deadline(&self) -> Option<u64> {
        self.confirm_at
    }

    pub fn tick(&mut self, now: u64) -> bool {
        if self.confirm_at.is_some_and(|t| now >= t) {
            self.confirm_at = None;
            if self.tablet && self.active && !self.visible {
                self.visible = true;
                self.dismissed = false;
            }
        }
        self.visible
    }

    pub fn handle(&mut self, e: Event, now: u64) -> bool {
        match e {
            Event::Activate => {
                self.active = true;
                let tapped = !self.taps || self.last_tap.is_some_and(|t| now.saturating_sub(t) <= TAP_WINDOW_MS);
                if let Some(t) = self.last_tap {
                    log::debug!("activate {} ms after the last tap", now.saturating_sub(t));
                }
                if self.tablet && !self.dismissed && tapped {
                    self.visible = true;
                }
            }
            Event::Deactivate => {
                self.active = false;
                self.dismissed = false;
                self.confirm_at = None;
                if !self.manual {
                    self.visible = false;
                }
            }
            Event::Tap => {
                self.last_tap = Some(now);
                if self.tablet && self.active && !self.visible {
                    self.confirm_at = Some(now + CONFIRM_MS);
                }
            }
            Event::Show => self.show(),
            Event::Hide => self.hide(),
            Event::Toggle => {
                if self.visible {
                    self.hide()
                } else {
                    self.show()
                }
            }
            Event::Tablet(on) => {
                self.tablet = on;
                if !on {
                    self.visible = false;
                    self.manual = false;
                } else if self.active && !self.visible {
                    self.visible = true;
                    self.dismissed = false;
                }
            }
        }
        self.visible
    }

    fn show(&mut self) {
        self.visible = true;
        self.manual = true;
        self.dismissed = false;
    }

    fn hide(&mut self) {
        self.confirm_at = None;
        self.visible = false;
        self.manual = false;
        self.dismissed = true;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn activate_shows_in_tablet_mode_only() {
        let mut v = Visibility::new(false);
        assert!(!v.handle(Event::Activate, 0));
        let mut v = Visibility::new(true);
        assert!(v.handle(Event::Activate, 0));
    }

    #[test]
    fn deactivate_hides() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate, 0);
        assert!(!v.handle(Event::Deactivate, 0));
    }

    #[test]
    fn manual_hide_lasts_until_next_activation() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate, 0);
        v.handle(Event::Hide, 0);
        assert!(!v.visible());
        assert!(!v.handle(Event::Activate, 0)); // same field again: stays hidden
        v.handle(Event::Deactivate, 0);
        assert!(v.handle(Event::Activate, 0));
    }

    #[test]
    fn manual_show_works_in_laptop_mode() {
        let mut v = Visibility::new(false);
        assert!(v.handle(Event::Show, 0));
        assert!(!v.handle(Event::Toggle, 0));
        assert!(v.handle(Event::Toggle, 0));
    }

    #[test]
    fn manual_show_survives_without_field() {
        let mut v = Visibility::new(true);
        v.handle(Event::Show, 0);
        assert!(v.handle(Event::Deactivate, 0));
    }

    #[test]
    fn manual_show_clears_a_dismissal() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate, 0);
        v.handle(Event::Hide, 0);
        assert!(v.handle(Event::Show, 0));
    }

    #[test]
    fn keyboard_attached_hides() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate, 0);
        assert!(!v.handle(Event::Tablet(false), 0));
        assert!(!v.handle(Event::Activate, 0));
        v.handle(Event::Deactivate, 0);
        assert!(!v.handle(Event::Activate, 0)); // laptop mode: never on its own
    }

    #[test]
    fn entering_tablet_mode_in_a_field_shows() {
        // typing on the hardware keyboard, then detaching it: the field keeps the
        // focus, so no new activation will come
        let mut v = Visibility::new(false);
        v.handle(Event::Activate, 0);
        assert!(v.handle(Event::Tablet(true), 0));
        // and back and forth
        assert!(!v.handle(Event::Tablet(false), 0));
        assert!(v.handle(Event::Tablet(true), 0));
    }

    #[test]
    fn entering_tablet_mode_without_a_field_stays_hidden() {
        let mut v = Visibility::new(false);
        v.handle(Event::Activate, 0);
        v.handle(Event::Deactivate, 0);
        assert!(!v.handle(Event::Tablet(true), 0));
    }

    /// Tablet mode with touchd reporting taps.
    fn tapping() -> Visibility {
        let mut v = Visibility::new(true);
        v.set_taps(true);
        v
    }

    #[test]
    fn autofocus_without_a_tap_waits() {
        let mut v = tapping();
        assert!(!v.handle(Event::Activate, 1000));
    }

    #[test]
    fn a_field_tapped_shows() {
        let mut v = tapping();
        v.handle(Event::Tap, 1000);
        assert!(v.handle(Event::Activate, 1080));
    }

    #[test]
    fn a_late_activation_after_a_tap_waits() {
        // a tap on a link, then the new page focuses its field by itself
        let mut v = tapping();
        v.handle(Event::Tap, 1000);
        assert!(!v.handle(Event::Activate, 1000 + TAP_WINDOW_MS + 1));
    }

    #[test]
    fn tapping_the_waiting_field_shows() {
        let mut v = tapping();
        v.handle(Event::Activate, 1000);
        assert!(!v.handle(Event::Tap, 3000));
        assert_eq!(v.deadline(), Some(3000 + CONFIRM_MS));
        assert!(!v.tick(3000 + CONFIRM_MS - 1));
        assert!(v.tick(3000 + CONFIRM_MS));
        assert_eq!(v.deadline(), None);
    }

    #[test]
    fn a_tap_that_takes_the_focus_away_shows_nothing() {
        let mut v = tapping();
        v.handle(Event::Activate, 1000);
        v.handle(Event::Tap, 3000);
        v.handle(Event::Deactivate, 3040);
        assert_eq!(v.deadline(), None);
        assert!(!v.tick(3000 + CONFIRM_MS));
    }

    #[test]
    fn tapping_the_field_after_hiding_shows_again() {
        let mut v = tapping();
        v.handle(Event::Tap, 1000);
        v.handle(Event::Activate, 1050);
        assert!(!v.handle(Event::Hide, 2000));
        v.handle(Event::Tap, 4000);
        assert!(v.tick(4000 + CONFIRM_MS));
    }

    #[test]
    fn without_taps_a_field_shows_at_once() {
        // touchd not running (touch gestures off): no way to tell a tap from an autofocus
        let mut v = Visibility::new(true);
        assert!(v.handle(Event::Activate, 1000));
    }

    #[test]
    fn taps_do_nothing_in_laptop_mode() {
        let mut v = Visibility::new(false);
        v.set_taps(true);
        v.handle(Event::Tap, 1000);
        assert!(!v.handle(Event::Activate, 1050));
        v.handle(Event::Tap, 3000);
        assert_eq!(v.deadline(), None);
    }
}
