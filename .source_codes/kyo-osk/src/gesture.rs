//! What each finger does on the keyboard: taps, slides, long presses.
//!
//! Every touch is followed on its own (fast typing overlaps fingers). Times are
//! wl_touch times in ms; positions are logical px in the keys area.

pub use crate::layout::{KeyAction, Special};
use crate::layout::Layout;

/// Hold time before a letter offers its accents.
pub const LONG_MS: u32 = 400;
/// Hold time before Backspace starts repeating, then the repeat interval.
pub const REPEAT_DELAY_MS: u32 = 400;
pub const REPEAT_MS: u32 = 60;
/// Upward travel, in key heights, that types the secondary character.
pub const SLIDE_UP: f32 = 0.45;
/// Horizontal travel on Space for one cursor step.
pub const CURSOR_STEP: f32 = 14.0;
/// Leftward travel from Backspace for one deleted word.
pub const WORD_STEP: f32 = 40.0;
/// Downward travel, in keyboard heights, that hides the keyboard.
pub const HIDE_DRAG: f32 = 0.5;
/// A touch landing this close to the left or right screen edge may be an edge
/// swipe (touchd's 8 mm): Backspace waits for the lift, and sliding inward
/// EDGE_SWIPE_PX (touchd's 15 mm) makes the touch do nothing.
pub const EDGE_PX: f32 = 48.0;
pub const EDGE_SWIPE_PX: f32 = 90.0;

#[derive(Clone, Debug, PartialEq)]
pub enum Action {
    Text(String),
    Backspace,
    DeleteWord,
    Cursor(i32),
    Special(Special),
    Hide,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Feedback {
    Pressed(usize),
    Released(usize),
    /// Accent popup: key, choices, selected index.
    Accents(usize, Vec<char>, usize),
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Mode {
    Key,
    Accents(usize),
    Space,
    Backspace,
    Dead,
}

#[derive(Debug)]
struct Touch {
    id: i32,
    key: usize,
    x0: f32,
    y0: f32,
    x: f32,
    y: f32,
    t0: u32,
    /// Waiting for the long press that opens the accents.
    long: bool,
    mode: Mode,
    /// Space: cursor steps sent; Backspace: words deleted.
    steps: i32,
    next_repeat: Option<u32>,
    /// Landed in the edge band (see EDGE_PX).
    edge: bool,
    /// Backspace has deleted something already.
    fired: bool,
}

#[derive(Debug, Default)]
pub struct Gestures {
    touches: Vec<Touch>,
}

type Out = (Vec<Action>, Vec<Feedback>);

impl Gestures {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn down(&mut self, id: i32, x: f32, y: f32, t: u32, l: &Layout) -> Out {
        self.touches.retain(|tc| tc.id != id);
        let Some(key) = l.hit(x, y) else { return (vec![], vec![]) };
        let edge = x < EDGE_PX || x > l.width - EDGE_PX;
        let (mode, actions, next_repeat) = match l.keys[key].def.main {
            KeyAction::Special(Special::Space) => (Mode::Space, vec![], None),
            KeyAction::Special(Special::Backspace) => {
                let now = if edge { vec![] } else { vec![Action::Backspace] };
                (Mode::Backspace, now, Some(t + REPEAT_DELAY_MS))
            }
            _ => (Mode::Key, vec![], None),
        };
        let fired = !actions.is_empty();
        let long = mode == Mode::Key && !l.keys[key].def.accents.is_empty();
        self.touches.push(Touch { id, key, x0: x, y0: y, x, y, t0: t, long, mode, steps: 0, next_repeat, edge, fired });
        (actions, vec![Feedback::Pressed(key)])
    }

    pub fn motion(&mut self, id: i32, x: f32, y: f32, _t: u32, l: &Layout) -> Out {
        let Some(tc) = self.touches.iter_mut().find(|tc| tc.id == id) else { return (vec![], vec![]) };
        let (dx, dy) = (x - tc.x0, y - tc.y0);
        (tc.x, tc.y) = (x, y);
        let k = &l.keys[tc.key];
        // a finger that travels is a slide, not a long press
        if tc.long && (dx.abs() > 0.3 * k.w || dy.abs() > 0.3 * k.h) {
            tc.long = false;
        }
        // an edge swipe that happens to start on a key: it is touchd's, not ours
        if tc.edge && tc.mode != Mode::Dead && dx.abs() >= EDGE_SWIPE_PX {
            tc.mode = Mode::Dead;
            tc.long = false;
            tc.next_repeat = None;
            return (vec![], vec![Feedback::Released(tc.key)]);
        }
        if tc.mode != Mode::Dead && dy >= HIDE_DRAG * l.height {
            tc.mode = Mode::Dead;
            tc.next_repeat = None;
            return (vec![Action::Hide], vec![Feedback::Released(tc.key)]);
        }
        let mut actions = Vec::new();
        let mut feedback = Vec::new();
        match tc.mode {
            Mode::Space => {
                let steps = (dx / CURSOR_STEP).trunc() as i32;
                while tc.steps != steps {
                    let d = (steps - tc.steps).signum();
                    tc.steps += d;
                    actions.push(Action::Cursor(d));
                }
            }
            Mode::Backspace if !tc.edge => {
                let words = ((-dx) / WORD_STEP).floor().max(0.0) as i32;
                while tc.steps < words {
                    tc.steps += 1;
                    tc.next_repeat = None;
                    actions.push(Action::DeleteWord);
                }
            }
            Mode::Accents(sel) => {
                // the box under the finger (see Layout::popup_boxes)
                let (w, xs) = l.popup_boxes(tc.key, k.def.accents.len());
                let dist = |bx: f32| (bx + w / 2.0 - x).abs();
                let new = (0..xs.len()).min_by(|&a, &b| dist(xs[a]).total_cmp(&dist(xs[b]))).unwrap_or(sel);
                if new != sel {
                    tc.mode = Mode::Accents(new);
                    feedback.push(Feedback::Accents(tc.key, k.def.accents.clone(), new));
                }
            }
            Mode::Key | Mode::Backspace | Mode::Dead => {}
        }
        (actions, feedback)
    }

    pub fn up(&mut self, id: i32, _t: u32, l: &Layout) -> Out {
        let Some(i) = self.touches.iter().position(|tc| tc.id == id) else { return (vec![], vec![]) };
        let tc = self.touches.remove(i);
        let k = &l.keys[tc.key];
        let action = match tc.mode {
            Mode::Dead => None,
            Mode::Backspace => (!tc.fired).then_some(Action::Backspace),
            Mode::Space => (tc.steps == 0).then(|| Action::Text(" ".into())),
            Mode::Accents(sel) => Some(Action::Text(k.def.accents[sel].to_string())),
            Mode::Key => Some(match (k.def.main, k.def.secondary) {
                (KeyAction::Char(_), Some(sec)) if tc.y0 - tc.y >= SLIDE_UP * k.h => Action::Text(sec.to_string()),
                (KeyAction::Char(c), _) => Action::Text(c.to_string()),
                (KeyAction::Special(s), _) => Action::Special(s),
            }),
        };
        (action.into_iter().collect(), vec![Feedback::Released(tc.key)])
    }

    /// Fires what is due at `t`: accent popups and Backspace repeats.
    pub fn tick(&mut self, t: u32, l: &Layout) -> Out {
        let mut actions = Vec::new();
        let mut feedback = Vec::new();
        for tc in &mut self.touches {
            let k = &l.keys[tc.key];
            if tc.long && t >= tc.t0 + LONG_MS {
                tc.long = false;
                tc.mode = Mode::Accents(0);
                feedback.push(Feedback::Accents(tc.key, k.def.accents.clone(), 0));
            }
            if let Some(due) = tc.next_repeat {
                if t >= due {
                    tc.fired = true;
                    actions.push(Action::Backspace);
                    tc.next_repeat = Some(due + REPEAT_MS);
                }
            }
        }
        (actions, feedback)
    }

    pub fn next_deadline(&self) -> Option<u32> {
        self.touches
            .iter()
            .filter_map(|tc| tc.next_repeat.or(tc.long.then_some(tc.t0 + LONG_MS)))
            .min()
    }

    pub fn cancel_all(&mut self) -> Vec<Feedback> {
        self.touches.drain(..).map(|tc| Feedback::Released(tc.key)).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::layout::{build, Layout, PageId, Shape};

    fn abc() -> Layout {
        build(PageId::Abc, false, Shape { split: true, ..Shape::default() }, 1706.0, 355.0)
    }

    fn id_of(l: &Layout, main: KeyAction) -> usize {
        l.keys.iter().find(|k| k.def.main == main).unwrap().id
    }

    fn centre(l: &Layout, main: KeyAction) -> (f32, f32) {
        let k = &l.keys[id_of(l, main)];
        (k.x + k.w / 2.0, k.y + k.h / 2.0)
    }

    fn c(ch: char) -> KeyAction {
        KeyAction::Char(ch)
    }

    fn s(sp: Special) -> KeyAction {
        KeyAction::Special(sp)
    }

    fn text(t: &str) -> Action {
        Action::Text(t.into())
    }

    #[test]
    fn tap_types_on_release() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, c('g'));
        let (a, f) = g.down(1, x, y, 0, &l);
        assert!(a.is_empty());
        assert_eq!(f, vec![Feedback::Pressed(id_of(&l, c('g')))]);
        let (a, f) = g.up(1, 80, &l);
        assert_eq!(a, vec![text("g")]);
        assert_eq!(f, vec![Feedback::Released(id_of(&l, c('g')))]);
    }

    #[test]
    fn slide_up_types_secondary() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, c('w'));
        let h = l.keys[id_of(&l, c('w'))].h;
        g.down(1, x, y, 0, &l);
        g.motion(1, x, y - 0.5 * h, 60, &l);
        assert_eq!(g.up(1, 100, &l).0, vec![text("2")]);
    }

    #[test]
    fn small_upward_drift_still_types_the_letter() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, c('w'));
        let h = l.keys[id_of(&l, c('w'))].h;
        g.down(1, x, y, 0, &l);
        g.motion(1, x, y - 0.2 * h, 60, &l);
        assert_eq!(g.up(1, 100, &l).0, vec![text("w")]);
    }

    #[test]
    fn long_press_picks_accent() {
        let l = abc();
        let mut g = Gestures::new();
        let e = id_of(&l, c('e'));
        let (x, y) = centre(&l, c('e'));
        g.down(1, x, y, 1000, &l);
        assert_eq!(g.next_deadline(), Some(1000 + LONG_MS));
        let (a, f) = g.tick(1000 + LONG_MS, &l);
        assert!(a.is_empty());
        assert_eq!(f, vec![Feedback::Accents(e, vec!['é', 'è', 'ê', 'ë'], 0)]);
        let w = l.keys[e].w;
        let (_, f) = g.motion(1, x + w, y, 1500, &l);
        assert_eq!(f, vec![Feedback::Accents(e, vec!['é', 'è', 'ê', 'ë'], 1)]);
        assert_eq!(g.up(1, 1600, &l).0, vec![text("è")]);
    }

    #[test]
    fn period_bubble_follows_the_finger() {
        let l = abc();
        let mut g = Gestures::new();
        let p = id_of(&l, c('.'));
        let (x, y) = centre(&l, c('.'));
        g.down(1, x, y, 1000, &l);
        g.tick(1000 + LONG_MS, &l);
        let accents = l.keys[p].def.accents.clone();
        let (w, xs) = l.popup_boxes(p, accents.len());
        let (_, f) = g.motion(1, xs[5] + w / 2.0, y, 1500, &l);
        assert_eq!(f, vec![Feedback::Accents(p, accents.clone(), 5)]);
        assert_eq!(g.up(1, 1600, &l).0, vec![Action::Text(accents[5].to_string())]);
    }

    #[test]
    fn long_press_without_accents_still_types_the_key() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, c('g'));
        g.down(1, x, y, 0, &l);
        assert_eq!(g.next_deadline(), None);
        assert_eq!(g.up(1, 900, &l).0, vec![text("g")]);
    }

    #[test]
    fn space_slide_moves_cursor() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, s(Special::Space));
        g.down(1, x, y, 0, &l);
        let (a, _) = g.motion(1, x + 30.0, y, 50, &l);
        assert_eq!(a, vec![Action::Cursor(1), Action::Cursor(1)]);
        let (a, _) = g.motion(1, x + 20.0, y, 80, &l);
        assert_eq!(a, vec![Action::Cursor(-1)]);
        assert!(g.up(1, 100, &l).0.is_empty());
    }

    #[test]
    fn space_tap_types_a_space() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, s(Special::Space));
        g.down(1, x, y, 0, &l);
        assert_eq!(g.up(1, 50, &l).0, vec![text(" ")]);
    }

    #[test]
    fn backspace_repeats_while_held() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, s(Special::Backspace));
        assert_eq!(g.down(1, x, y, 0, &l).0, vec![Action::Backspace]);
        assert!(g.tick(399, &l).0.is_empty());
        assert_eq!(g.tick(REPEAT_DELAY_MS, &l).0, vec![Action::Backspace]);
        assert_eq!(g.next_deadline(), Some(REPEAT_DELAY_MS + REPEAT_MS));
        assert_eq!(g.tick(REPEAT_DELAY_MS + REPEAT_MS, &l).0, vec![Action::Backspace]);
        assert!(g.up(1, 500, &l).0.is_empty());
        assert!(g.tick(600, &l).0.is_empty());
        assert_eq!(g.next_deadline(), None);
    }

    #[test]
    fn backspace_slide_left_deletes_words() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, s(Special::Backspace));
        g.down(1, x, y, 0, &l);
        let (a, _) = g.motion(1, x - 85.0, y, 100, &l);
        assert_eq!(a, vec![Action::DeleteWord, Action::DeleteWord]);
        assert!(g.tick(2000, &l).0.is_empty());
        assert!(g.up(1, 2100, &l).0.is_empty());
    }

    #[test]
    fn special_keys_act_on_release() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, s(Special::Enter));
        assert!(g.down(1, x, y, 0, &l).0.is_empty());
        assert_eq!(g.up(1, 50, &l).0, vec![Action::Special(Special::Enter)]);
    }

    #[test]
    fn drag_down_hides_without_typing() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, c('q'));
        g.down(1, x, y, 0, &l);
        let (a, _) = g.motion(1, x, y + 0.55 * l.height, 100, &l);
        assert_eq!(a, vec![Action::Hide]);
        assert!(g.up(1, 150, &l).0.is_empty());
    }

    /// A finger near the screen's left or right edge, sliding inward like an edge swipe.
    fn edge_swipe(g: &mut Gestures, l: &Layout, x0: f32, y: f32, dx: f32) -> Vec<Action> {
        let mut out = g.down(1, x0, y, 0, l).0;
        for i in 1..=10 {
            out.extend(g.motion(1, x0 + dx * i as f32 / 10.0, y, i * 15, l).0);
        }
        out.extend(g.tick(160, l).0);
        out.extend(g.up(1, 170, l).0);
        out
    }

    #[test]
    fn edge_swipe_from_backspace_deletes_nothing() {
        let l = abc();
        let (_, y) = centre(&l, s(Special::Backspace));
        assert_eq!(edge_swipe(&mut Gestures::new(), &l, l.width - 10.0, y, -150.0), vec![]);
    }

    #[test]
    fn edge_swipe_over_letters_types_nothing() {
        let l = abc();
        let (_, y) = centre(&l, c('p'));
        assert_eq!(edge_swipe(&mut Gestures::new(), &l, l.width - 10.0, y, -150.0), vec![]);
        let (_, y) = centre(&l, c('q'));
        assert_eq!(edge_swipe(&mut Gestures::new(), &l, 6.0, y, 150.0), vec![]);
    }

    #[test]
    fn taps_near_the_edge_still_type() {
        let l = abc();
        let mut g = Gestures::new();
        let (_, y) = centre(&l, c('q'));
        g.down(1, 10.0, y, 0, &l);
        assert_eq!(g.up(1, 80, &l).0, vec![text("q")]);
        let (_, y) = centre(&l, s(Special::Backspace));
        assert_eq!(g.down(2, l.width - 10.0, y, 100, &l).0, vec![]);
        assert_eq!(g.up(2, 180, &l).0, vec![Action::Backspace]);
    }

    #[test]
    fn backspace_held_near_the_edge_repeats() {
        let l = abc();
        let mut g = Gestures::new();
        let (_, y) = centre(&l, s(Special::Backspace));
        assert_eq!(g.down(1, l.width - 10.0, y, 0, &l).0, vec![]);
        assert_eq!(g.tick(REPEAT_DELAY_MS, &l).0, vec![Action::Backspace]);
        assert_eq!(g.tick(REPEAT_DELAY_MS + REPEAT_MS, &l).0, vec![Action::Backspace]);
        assert_eq!(g.up(1, REPEAT_DELAY_MS + 70, &l).0, vec![]);
    }

    #[test]
    fn overlapping_taps_type_both_in_order() {
        let l = abc();
        let mut g = Gestures::new();
        let (ax, ay) = centre(&l, c('a'));
        let (sx, sy) = centre(&l, c('s'));
        g.down(1, ax, ay, 0, &l);
        g.down(2, sx, sy, 30, &l);
        assert_eq!(g.up(1, 60, &l).0, vec![text("a")]);
        assert_eq!(g.up(2, 90, &l).0, vec![text("s")]);
    }

    #[test]
    fn cancel_all_stops_repeat_and_types_nothing() {
        let l = abc();
        let mut g = Gestures::new();
        let (x, y) = centre(&l, s(Special::Backspace));
        g.down(1, x, y, 0, &l);
        let f = g.cancel_all();
        assert_eq!(f, vec![Feedback::Released(id_of(&l, s(Special::Backspace)))]);
        assert!(g.tick(1000, &l).0.is_empty());
        assert!(g.up(1, 1100, &l).0.is_empty());
    }

    #[test]
    fn touch_outside_the_keys_is_ignored() {
        let l = abc();
        let mut g = Gestures::new();
        assert_eq!(g.down(1, -10.0, 5.0, 0, &l), (vec![], vec![]));
        assert_eq!(g.up(1, 50, &l), (vec![], vec![]));
    }
}
