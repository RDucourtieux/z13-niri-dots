//! Keys, pages and where each key sits on the keyboard.
//!
//! The letter page follows the tablet keyboards of Android, iPad and Windows:
//! Backspace top right, Enter on the second row, comma, period and apostrophe
//! next to the letters. Rows are one block; with `Shape::split` (landscape
//! option) every row is cut in two halves for two thumbs, with a gap of
//! `SPLIT` x width in the middle.

/// Gap between keys, in logical px.
pub const GAP: f32 = 6.0;
/// Padding around the keys, in logical px.
pub const PAD: f32 = 8.0;
/// Width of the middle gap in landscape, as a fraction of the keyboard width.
pub const SPLIT: f32 = 0.12;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum PageId {
    Abc,
    Sym,
    More,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Special {
    Shift,
    Backspace,
    Enter,
    Space,
    Page(PageId),
    Hide,
    ExtraRow,
    Ctrl,
    Tab,
    Esc,
    Left,
    Right,
    Up,
    Down,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum KeyAction {
    Char(char),
    Special(Special),
}

#[derive(Clone, Debug, PartialEq)]
pub struct KeyDef {
    pub label: String,
    pub main: KeyAction,
    /// Typed by a slide up on the key.
    pub secondary: Option<char>,
    /// Offered by a long press.
    pub accents: Vec<char>,
    /// Width in key units.
    pub width: f32,
}

#[derive(Clone, Debug)]
pub struct KeyRect {
    pub id: usize,
    pub def: KeyDef,
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

#[derive(Clone, Debug)]
pub struct Layout {
    pub keys: Vec<KeyRect>,
    pub width: f32,
    pub height: f32,
}

/// Keyboard height for an output of `out_w` x `out_h` logical px, times the
/// size setting's `factor`.
pub fn keyboard_height(out_w: f32, out_h: f32, factor: f32) -> f32 {
    let base = if out_w > out_h { out_h / 3.0 } else { out_w * 5.0 / 16.0 };
    (base * factor).round()
}

/// What changes the shape of the keyboard besides the page.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Shape {
    /// Ctrl, Tab, Esc and arrows above the keys.
    pub extra_row: bool,
    /// Digits above the letters (letter page only).
    pub number_row: bool,
    /// Two halves with a gap in the middle.
    pub split: bool,
}

fn secondary_of(c: char) -> Option<char> {
    let rows = [("qwertyuiop", "1234567890"), ("asdfghjkl", "@#$%&-+()"), ("zxcvbnm", "*\"':;!?")];
    rows.iter().find_map(|(keys, sec)| keys.find(c).map(|i| sec.chars().nth(i).unwrap()))
}

fn accents_of(c: char) -> Vec<char> {
    let s = match c {
        'a' => "àâäæá",
        'e' => "éèêë",
        'i' => "îïí",
        'o' => "ôöœó",
        'u' => "ùûüú",
        'c' => "ç",
        'n' => "ñ",
        'y' => "ÿ",
        _ => "",
    };
    s.chars().collect()
}

fn upper(c: char) -> char {
    c.to_uppercase().next().unwrap_or(c)
}

fn ch(c: char, shift: bool) -> KeyDef {
    let letter = c.is_ascii_lowercase();
    let main = if shift && letter { upper(c) } else { c };
    let accents = if letter { accents_of(c) } else { Vec::new() };
    KeyDef {
        label: main.to_string(),
        main: KeyAction::Char(main),
        secondary: if letter { secondary_of(c) } else { None },
        accents: if shift { accents.into_iter().map(upper).collect() } else { accents },
        width: 1.0,
    }
}

/// A punctuation key of the letter page: slide up types `secondary`, a long
/// press offers `more` (the key's own char first, so releasing in place types it).
fn punct(c: char, secondary: char, more: &str) -> KeyDef {
    let accents = if more.is_empty() { Vec::new() } else { std::iter::once(c).chain(more.chars()).collect() };
    KeyDef { secondary: Some(secondary), accents, ..ch(c, false) }
}

fn sp(s: Special, width: f32) -> KeyDef {
    let label = match s {
        Special::Shift => "⇧",
        Special::Backspace => "⌫",
        Special::Enter => "⏎",
        Special::Space => "",
        Special::Page(PageId::Abc) => "ABC",
        Special::Page(PageId::Sym) => "?123",
        Special::Page(PageId::More) => "=\\<",
        Special::Hide => "▾",
        Special::ExtraRow => "⋯",
        Special::Ctrl => "Ctrl",
        Special::Tab => "Tab",
        Special::Esc => "Esc",
        Special::Left => "←",
        Special::Right => "→",
        Special::Up => "↑",
        Special::Down => "↓",
    };
    KeyDef { label: label.into(), main: KeyAction::Special(s), secondary: None, accents: Vec::new(), width }
}

fn chars(s: &str, shift: bool) -> Vec<KeyDef> {
    s.chars().map(|c| ch(c, shift)).collect()
}

fn widen(mut keys: Vec<KeyDef>, w: f32) -> Vec<KeyDef> {
    keys.iter_mut().for_each(|k| k.width = w);
    keys
}

/// A row: its keys and, when split, how many of them go in the left half.
struct Row {
    keys: Vec<KeyDef>,
    left: usize,
}

/// Rows are 11.5 units wide; split, 5 units on the left and 6.5 on the right.
const ROW: f32 = 11.5;
const LEFT: f32 = 5.0;
const RIGHT: f32 = ROW - LEFT;

/// Ten keys spread over a whole row (both halves when split).
fn spread(keys: Vec<KeyDef>, split: bool) -> Row {
    let keys = if split {
        let mut k = keys;
        let right = widen(k.split_off(5), RIGHT / 5.0);
        let mut left = widen(k, LEFT / 5.0);
        left.extend(right);
        left
    } else {
        let n = keys.len() as f32;
        widen(keys, ROW / n)
    };
    Row { keys, left: 5 }
}

/// `page`, Space, Hide: the same bottom row on every page.
fn bottom(page: PageId, split: bool) -> Row {
    let mut keys = vec![sp(Special::Page(page), 1.5), sp(Special::ExtraRow, 1.0)];
    if split {
        keys.extend([sp(Special::Space, LEFT - 2.5), sp(Special::Space, RIGHT - 1.0)]);
    } else {
        keys.push(sp(Special::Space, ROW - 3.5));
    }
    keys.push(sp(Special::Hide, 1.0));
    Row { keys, left: 3 }
}

/// Ten keys then `last` (1.5 units).
fn ten_and(keys: Vec<KeyDef>, last: Special) -> Row {
    let mut keys = keys;
    keys.push(sp(last, 1.5));
    Row { keys, left: 5 }
}

/// `side` key, seven keys, comma, period, `side` key again (like the two Shifts).
fn third(side: Special, seven: Vec<KeyDef>, abc: bool) -> Row {
    let mut keys = vec![sp(side, 1.0)];
    keys.extend(seven);
    if abc {
        keys.push(punct(',', '!', ""));
        keys.push(punct('.', '?', ",?!'\":;-…()@/"));
    } else {
        keys.extend([ch(',', false), ch('.', false)]);
    }
    keys.push(sp(side, 1.5));
    Row { keys, left: 5 }
}

fn rows(page: PageId, shift: bool, shape: Shape) -> Vec<Row> {
    let split = shape.split;
    let mut out = Vec::new();
    if shape.extra_row {
        let (wl, wr) = if split { (LEFT / 3.0, RIGHT / 4.0) } else { (ROW / 7.0, ROW / 7.0) };
        let mut keys: Vec<KeyDef> = [Special::Ctrl, Special::Tab, Special::Esc].iter().map(|&s| sp(s, wl)).collect();
        keys.extend([Special::Left, Special::Down, Special::Up, Special::Right].iter().map(|&s| sp(s, wr)));
        out.push(Row { keys, left: 3 });
    }
    match page {
        PageId::Abc => {
            if shape.number_row {
                out.push(spread(chars("1234567890", false), split));
            }
            out.push(ten_and(chars("qwertyuiop", shift), Special::Backspace));
            let mut r2 = chars("asdfghjkl", shift);
            r2.push(punct('\'', '"', "\"«»’"));
            out.push(ten_and(r2, Special::Enter));
            out.push(third(Special::Shift, chars("zxcvbnm", shift), true));
            out.push(bottom(PageId::Sym, split));
        }
        PageId::Sym => {
            out.push(ten_and(chars("1234567890", false), Special::Backspace));
            out.push(ten_and(chars("@#$%&-+()/", false), Special::Enter));
            out.push(third(Special::Page(PageId::More), chars("*\"':;!?", false), false));
            out.push(bottom(PageId::Abc, split));
        }
        PageId::More => {
            out.push(ten_and(chars("~`|\\<>{}[]", false), Special::Backspace));
            out.push(ten_and(chars("^_=éèêàçù€", false), Special::Enter));
            out.push(third(Special::Page(PageId::Sym), chars("ëïôâî£°", false), false));
            out.push(bottom(PageId::Abc, split));
        }
    }
    out
}

/// Lays out `page` in a `width` x `height` keyboard.
pub fn build(page: PageId, shift: bool, shape: Shape, width: f32, height: f32) -> Layout {
    let rows = rows(page, shift, shape);
    let n = rows.len() as f32;
    let key_h = (height - 2.0 * PAD - GAP * (n - 1.0)) / n;
    let units = |ks: &[KeyDef]| ks.iter().map(|d| d.width).sum::<f32>();
    let widest = |f: &dyn Fn(&Row) -> f32| rows.iter().map(f).fold(0.0f32, f32::max);
    // A key of width w spans w units + (w-1) gaps, so a run of keys totalling
    // u units is u units + (u-1) gaps wide.
    let (unit, left_end, split) = if shape.split {
        let lu = widest(&|r| units(&r.keys[..r.left]));
        let ru = widest(&|r| units(&r.keys[r.left..]));
        let split = SPLIT * width;
        let unit = (width - 2.0 * PAD - split - GAP * (lu - 1.0) - GAP * (ru - 1.0)) / (lu + ru);
        (unit, PAD + lu * unit + GAP * (lu - 1.0), split)
    } else {
        let u = widest(&|r| units(&r.keys));
        ((width - 2.0 * PAD - GAP * (u - 1.0)) / u, 0.0, 0.0)
    };
    let span = |d: &KeyDef| unit * d.width + GAP * (d.width - 1.0);
    let run = |ks: &[KeyDef]| -> f32 {
        ks.iter().map(|d| span(d)).sum::<f32>() + GAP * (ks.len().saturating_sub(1)) as f32
    };

    let mut keys = Vec::new();
    for (r, row) in rows.into_iter().enumerate() {
        let y = PAD + r as f32 * (key_h + GAP);
        let place = |ks: &[KeyDef], mut x: f32, keys: &mut Vec<KeyRect>| {
            for d in ks {
                let w = span(d);
                keys.push(KeyRect { id: keys.len(), def: d.clone(), x, y, w, h: key_h });
                x += w + GAP;
            }
        };
        if shape.split {
            let (l, rt) = row.keys.split_at(row.left);
            // left half hugs the middle gap, right half starts at it
            place(l, left_end - run(l), &mut keys);
            place(rt, left_end + split, &mut keys);
        } else {
            let w = run(&row.keys);
            place(&row.keys, (width - w) / 2.0, &mut keys);
        }
    }
    Layout { keys, width, height }
}

impl Layout {
    /// Boxes of an `n`-box popup (accents, punctuation) over `key`: their width
    /// and left edges in order. Box 0 sits over the key, under the finger; the
    /// others go towards the side with more room, narrower than the key if
    /// they would not fit (Android does the same).
    pub fn popup_boxes(&self, key: usize, n: usize) -> (f32, Vec<f32>) {
        let Some(k) = self.keys.get(key) else { return (0.0, Vec::new()) };
        let mid = k.x + k.w / 2.0;
        let (room_l, room_r) = (mid - PAD, self.width - PAD - mid);
        let right = room_r >= room_l;
        let nf = n as f32;
        // box 0 centred on the key: w/2 + (n-1)(w+GAP) must fit in the room
        let w = k.w.min((room_l.max(room_r) - GAP * (nf - 1.0)) / (nf - 0.5).max(0.5));
        let x0 = (mid - w / 2.0).clamp(PAD, self.width - PAD - w);
        let step = if right { w + GAP } else { -(w + GAP) };
        (w, (0..n).map(|i| x0 + i as f32 * step).collect())
    }

    /// Key under (x, y); in a gap, the nearest key. None outside the keyboard.
    pub fn hit(&self, x: f32, y: f32) -> Option<usize> {
        if x < 0.0 || y < 0.0 || x > self.width || y > self.height {
            return None;
        }
        let dist = |k: &KeyRect| {
            let dx = (k.x - x).max(x - (k.x + k.w)).max(0.0);
            let dy = (k.y - y).max(y - (k.y + k.h)).max(0.0);
            dx * dx + dy * dy
        };
        self.keys
            .iter()
            .min_by(|a, b| dist(a).partial_cmp(&dist(b)).unwrap())
            .map(|k| k.id)
    }
}

/// Every character a key can type (main, secondary, accents, both cases), plus space.
pub fn all_chars() -> Vec<char> {
    let mut out = vec![' '];
    for page in [PageId::Abc, PageId::Sym, PageId::More] {
        for shift in [false, true] {
            for row in rows(page, shift, Shape { number_row: true, ..Shape::default() }) {
                for k in row.keys {
                    if let KeyAction::Char(c) = k.main {
                        out.push(c);
                    }
                    out.extend(k.secondary);
                    out.extend(k.accents);
                }
            }
        }
    }
    out.sort_unstable();
    out.dedup();
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;

    const FULL: Shape = Shape { extra_row: false, number_row: false, split: false };
    const SPLIT_SHAPE: Shape = Shape { extra_row: false, number_row: false, split: true };

    fn abc(landscape: bool) -> Layout {
        if landscape {
            build(PageId::Abc, false, FULL, 1706.0, 355.0)
        } else {
            build(PageId::Abc, false, FULL, 1066.0, 333.0)
        }
    }

    fn split() -> Layout {
        build(PageId::Abc, false, SPLIT_SHAPE, 1706.0, 355.0)
    }

    fn key(l: &Layout, c: char) -> KeyRect {
        l.keys
            .iter()
            .find(|k| matches!(k.def.main, KeyAction::Char(ch) if ch == c))
            .unwrap()
            .clone()
    }

    fn special(l: &Layout, s: Special) -> KeyRect {
        l.keys.iter().find(|k| k.def.main == KeyAction::Special(s)).unwrap().clone()
    }

    fn rows(l: &Layout) -> usize {
        l.keys.iter().map(|k| k.y.round() as i32).collect::<BTreeSet<_>>().len()
    }

    fn all_layouts() -> Vec<Layout> {
        let mut all = Vec::new();
        for p in [PageId::Abc, PageId::Sym, PageId::More] {
            for extra_row in [false, true] {
                for number_row in [false, true] {
                    for split in [false, true] {
                        let s = Shape { extra_row, number_row, split };
                        all.push(build(p, false, s, 1706.0, 355.0));
                        all.push(build(p, false, Shape { split: false, ..s }, 1066.0, 333.0));
                    }
                }
            }
        }
        all
    }

    #[test]
    fn height_is_a_third_in_landscape() {
        assert_eq!(keyboard_height(1706.0, 1066.0, 1.0), 355.0);
    }

    #[test]
    fn height_is_five_sixteenths_of_width_in_portrait() {
        assert_eq!(keyboard_height(1066.0, 1706.0, 1.0), 333.0);
    }

    #[test]
    fn height_follows_the_size_setting() {
        assert_eq!(keyboard_height(1706.0, 1066.0, 0.85), 302.0);
        assert_eq!(keyboard_height(1706.0, 1066.0, 1.15), 409.0);
    }

    #[test]
    fn abc_has_four_rows_and_q_top_left() {
        let l = abc(true);
        let q = key(&l, 'q');
        assert!(q.x < 20.0 && q.y < 20.0, "q at {},{}", q.x, q.y);
        assert_eq!(rows(&l), 4);
    }

    #[test]
    fn punctuation_sits_on_the_letter_page() {
        let l = abc(true);
        let (comma, period, apos, m) = (key(&l, ','), key(&l, '.'), key(&l, '\''), key(&l, 'm'));
        assert_eq!(comma.y, m.y);
        assert_eq!(period.y, m.y);
        assert!(comma.x > m.x && period.x > comma.x);
        assert_eq!(apos.y, key(&l, 'l').y);
        assert!(apos.x > key(&l, 'l').x);
        assert_eq!(comma.def.secondary, Some('!'));
        assert_eq!(period.def.secondary, Some('?'));
        assert_eq!(apos.def.secondary, Some('"'));
    }

    #[test]
    fn backspace_top_right_and_enter_on_the_second_row() {
        for l in [abc(true), abc(false), split()] {
            let bs = special(&l, Special::Backspace);
            let enter = special(&l, Special::Enter);
            assert_eq!(bs.y, key(&l, 'p').y);
            assert!(bs.x > key(&l, 'p').x);
            assert_eq!(enter.y, key(&l, 'a').y);
            assert!(enter.x > key(&l, '\'').x);
        }
    }

    #[test]
    fn two_shift_keys_on_the_third_row() {
        let l = abc(true);
        let shifts: Vec<_> = l.keys.iter().filter(|k| k.def.main == KeyAction::Special(Special::Shift)).collect();
        assert_eq!(shifts.len(), 2);
        assert!(shifts.iter().all(|k| k.y == key(&l, 'z').y));
    }

    #[test]
    fn full_keyboard_by_default_in_landscape() {
        let l = abc(true);
        let (t, y) = (key(&l, 't'), key(&l, 'y'));
        assert!((y.x - (t.x + t.w) - GAP).abs() < 0.5, "gap {}", y.x - (t.x + t.w));
        let spaces = l.keys.iter().filter(|k| k.def.main == KeyAction::Special(Special::Space)).count();
        assert_eq!(spaces, 1);
    }

    #[test]
    fn split_option_splits_between_t_and_y() {
        let l = split();
        let (t, y) = (key(&l, 't'), key(&l, 'y'));
        assert!(y.x - (t.x + t.w) >= SPLIT * 1706.0 - 1.0, "gap {}", y.x - (t.x + t.w));
        let spaces = l.keys.iter().filter(|k| k.def.main == KeyAction::Special(Special::Space)).count();
        assert_eq!(spaces, 2);
    }

    #[test]
    fn rows_reach_both_edges() {
        for l in [abc(true), abc(false), split()] {
            let mut by_row: std::collections::BTreeMap<i32, (f32, f32)> = Default::default();
            for k in &l.keys {
                let e = by_row.entry(k.y.round() as i32).or_insert((f32::MAX, 0.0));
                e.0 = e.0.min(k.x);
                e.1 = e.1.max(k.x + k.w);
            }
            for (y, (lo, hi)) in by_row {
                assert!((lo - PAD).abs() < 0.5, "row {y} starts at {lo}");
                assert!((hi - (l.width - PAD)).abs() < 0.5, "row {y} ends at {hi}");
            }
        }
    }

    #[test]
    fn number_row_adds_digits_above_the_letters() {
        let s = Shape { number_row: true, ..FULL };
        let l = build(PageId::Abc, false, s, 1706.0, 355.0);
        assert_eq!(rows(&l), 5);
        assert!(key(&l, '1').y < key(&l, 'q').y);
        // the symbol pages already start with the digits
        assert_eq!(rows(&build(PageId::Sym, false, s, 1706.0, 355.0)), 4);
    }

    #[test]
    fn keys_stay_inside_the_keyboard() {
        for l in all_layouts() {
            for k in &l.keys {
                assert!(k.x >= 0.0 && k.y >= 0.0, "{:?}", k.def.label);
                assert!(k.x + k.w <= l.width + 0.5 && k.y + k.h <= l.height + 0.5, "{:?}", k.def.label);
            }
        }
    }

    #[test]
    fn every_page_has_hide_extra_row_and_backspace() {
        for l in all_layouts() {
            for s in [Special::Hide, Special::ExtraRow, Special::Backspace, Special::Enter] {
                assert!(l.keys.iter().any(|k| k.def.main == KeyAction::Special(s)), "{s:?} missing");
            }
        }
    }

    #[test]
    fn hit_finds_key_and_nearest_in_gap() {
        let l = abc(true);
        let g = key(&l, 'g');
        assert_eq!(l.hit(g.x + g.w / 2.0, g.y + g.h / 2.0), Some(g.id));
        let in_gap = l.hit(g.x + g.w + GAP / 2.0, g.y + g.h / 2.0).unwrap();
        let label = &l.keys[in_gap].def.label;
        assert!(label == "g" || label == "h", "got {label}");
        assert_eq!(l.hit(-5.0, -5.0), None);
    }

    #[test]
    fn extra_row_adds_a_row_on_top() {
        let l = build(PageId::Abc, false, Shape { extra_row: true, ..SPLIT_SHAPE }, 1706.0, 355.0);
        assert_eq!(rows(&l), 5);
        let ctrl = special(&l, Special::Ctrl);
        assert!(l.keys.iter().all(|k| k.y >= ctrl.y - 0.5));
    }

    #[test]
    fn shift_uppercases_labels_and_accents() {
        let l = build(PageId::Abc, true, FULL, 1706.0, 355.0);
        let e = key(&l, 'E');
        assert_eq!(e.def.label, "E");
        assert_eq!(e.def.accents[0], 'É');
        assert_eq!(key(&l, ',').def.label, ",");
    }

    #[test]
    fn secondary_and_accents_on_letters() {
        let l = abc(true);
        assert_eq!(key(&l, 'w').def.secondary, Some('2'));
        assert_eq!(key(&l, 'e').def.accents, vec!['é', 'è', 'ê', 'ë']);
        assert_eq!(key(&l, 'g').def.accents, Vec::<char>::new());
    }

    #[test]
    fn period_long_press_offers_punctuation() {
        let a = key(&abc(true), '.').def.accents;
        assert_eq!(a[0], '.', "a long press released in place still types a period");
        for c in [',', '?', '!', '\'', '"', ':', ';', '-', '…', '(', ')', '@'] {
            assert!(a.contains(&c), "missing {c}");
        }
    }

    #[test]
    fn popup_starts_over_the_key_and_fits() {
        for l in [abc(true), abc(false), split()] {
            for c in ['.', 'e', 'o', 'a', '\''] {
                let k = key(&l, c);
                let n = k.def.accents.len();
                let (w, xs) = l.popup_boxes(k.id, n);
                assert_eq!(xs.len(), n);
                assert!(w <= k.w + 0.01 && w > 40.0, "{c}: box width {w}");
                let mid = k.x + k.w / 2.0;
                assert!((xs[0] + w / 2.0 - mid).abs() < 1.0, "{c}: first box not over the key");
                for x in &xs {
                    assert!(*x >= PAD - 0.5 && x + w <= l.width - PAD + 0.5, "{c}: box at {x} outside");
                }
            }
        }
    }

    #[test]
    fn popup_grows_towards_the_roomier_side() {
        let l = abc(true);
        let (_, e) = l.popup_boxes(key(&l, 'e').id, 4);
        assert!(e[1] > e[0]);
        let (_, p) = l.popup_boxes(key(&l, '.').id, 4);
        assert!(p[1] < p[0]);
    }

    #[test]
    fn symbol_pages_have_a_way_back() {
        for p in [PageId::Sym, PageId::More] {
            let l = build(p, false, FULL, 1706.0, 355.0);
            assert!(l.keys.iter().any(|k| k.def.main == KeyAction::Special(Special::Page(PageId::Abc))));
            assert_eq!(rows(&l), 4);
        }
    }

    #[test]
    fn every_char_lists_all_typable_characters() {
        let cs = all_chars();
        for c in ['q', 'Q', '1', '@', 'é', 'É', '€', '~', 'ç', 'Ç', '…', '«', '»'] {
            assert!(cs.contains(&c), "missing {c}");
        }
    }
}
