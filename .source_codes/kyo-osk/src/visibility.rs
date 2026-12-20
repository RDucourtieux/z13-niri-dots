//! When the keyboard is on screen.
//!
//! - `Activate` (a text field got focus) shows it in tablet mode, unless the user
//!   dismissed it for this field.
//! - `Deactivate` hides it, unless it was shown by hand; it also ends a dismissal.
//! - `Hide` (swipe down, ▾, IPC) hides it until the next field or a manual show.
//! - `Show` / `Toggle` work in any mode. `Tablet(false)` (keyboard attached) hides it;
//!   `Tablet(true)` (keyboard detached) shows it if a text field has the focus, since
//!   that field will send no new activation.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event {
    Activate,
    Deactivate,
    Show,
    Hide,
    Toggle,
    Tablet(bool),
}

#[derive(Debug)]
pub struct Visibility {
    tablet: bool,
    visible: bool,
    dismissed: bool,
    manual: bool,
    /// A text field has the focus (between Activate and Deactivate).
    active: bool,
}

impl Visibility {
    pub fn new(tablet: bool) -> Self {
        Self { tablet, visible: false, dismissed: false, manual: false, active: false }
    }

    pub fn visible(&self) -> bool {
        self.visible
    }

    pub fn handle(&mut self, e: Event) -> bool {
        match e {
            Event::Activate => {
                self.active = true;
                if self.tablet && !self.dismissed {
                    self.visible = true;
                }
            }
            Event::Deactivate => {
                self.active = false;
                self.dismissed = false;
                if !self.manual {
                    self.visible = false;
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
        assert!(!v.handle(Event::Activate));
        let mut v = Visibility::new(true);
        assert!(v.handle(Event::Activate));
    }

    #[test]
    fn deactivate_hides() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate);
        assert!(!v.handle(Event::Deactivate));
    }

    #[test]
    fn manual_hide_lasts_until_next_activation() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate);
        v.handle(Event::Hide);
        assert!(!v.visible());
        assert!(!v.handle(Event::Activate)); // same field again: stays hidden
        v.handle(Event::Deactivate);
        assert!(v.handle(Event::Activate));
    }

    #[test]
    fn manual_show_works_in_laptop_mode() {
        let mut v = Visibility::new(false);
        assert!(v.handle(Event::Show));
        assert!(!v.handle(Event::Toggle));
        assert!(v.handle(Event::Toggle));
    }

    #[test]
    fn manual_show_survives_without_field() {
        let mut v = Visibility::new(true);
        v.handle(Event::Show);
        assert!(v.handle(Event::Deactivate));
    }

    #[test]
    fn manual_show_clears_a_dismissal() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate);
        v.handle(Event::Hide);
        assert!(v.handle(Event::Show));
    }

    #[test]
    fn keyboard_attached_hides() {
        let mut v = Visibility::new(true);
        v.handle(Event::Activate);
        assert!(!v.handle(Event::Tablet(false)));
        assert!(!v.handle(Event::Activate));
        v.handle(Event::Deactivate);
        assert!(!v.handle(Event::Activate)); // laptop mode: never on its own
    }

    #[test]
    fn entering_tablet_mode_in_a_field_shows() {
        // typing on the hardware keyboard, then detaching it: the field keeps the
        // focus, so no new activation will come
        let mut v = Visibility::new(false);
        v.handle(Event::Activate);
        assert!(v.handle(Event::Tablet(true)));
        // and back and forth
        assert!(!v.handle(Event::Tablet(false)));
        assert!(v.handle(Event::Tablet(true)));
    }

    #[test]
    fn entering_tablet_mode_without_a_field_stays_hidden() {
        let mut v = Visibility::new(false);
        v.handle(Event::Activate);
        v.handle(Event::Deactivate);
        assert!(!v.handle(Event::Tablet(true)));
    }
}
