//! Keys, pages and where each key sits on the keyboard.
//!
//! Rows follow the lock screen keyboard (quickshell/lock/TouchKeyboard.qml). In
//! landscape every row is split in two halves for two thumbs, with a gap of
//! `SPLIT` x width in the middle; in portrait the rows are one block.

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

/// Keyboard height for an output of `out_w` x `out_h` logical px.
pub fn keyboard_height(out_w: f32, out_h: f32) -> f32 {
    if out_w > out_h {
        (out_h / 3.0).round()
    } else {
        (out_w * 5.0 / 16.0).round()
    }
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

/// A row: its keys and, in landscape, how many of them go in the left half.
struct Row {
    keys: Vec<KeyDef>,
    left: usize,
}

fn bottom(first: KeyDef, second: KeyDef, landscape: bool, abc: bool) -> Row {
    // 10 units: first 1.5, second 1, space 4.5, [Hide 1 | '.' 1], Enter 2
    let fourth = if abc { sp(Special::Hide, 1.0) } else { ch('.', false) };
    let keys = if landscape {
        vec![first, second, sp(Special::Space, 2.5), sp(Special::Space, 2.0), fourth, sp(Special::Enter, 2.0)]
    } else {
        vec![first, second, sp(Special::Space, 4.5), fourth, sp(Special::Enter, 2.0)]
    };
    Row { keys, left: 3 }
}

fn rows(page: PageId, shift: bool, extra: bool, landscape: bool) -> Vec<Row> {
    let mut out = Vec::new();
    if extra {
        // landscape: Ctrl Tab Esc fill the left half, the four arrows the right half
        let (wl, wr) = if landscape { (5.0 / 3.0, 5.0 / 4.0) } else { (10.0 / 7.0, 10.0 / 7.0) };
        let mut keys: Vec<KeyDef> = [Special::Ctrl, Special::Tab, Special::Esc].iter().map(|&s| sp(s, wl)).collect();
        keys.extend([Special::Left, Special::Down, Special::Up, Special::Right].iter().map(|&s| sp(s, wr)));
        out.push(Row { keys, left: 3 });
    }
    match page {
        PageId::Abc => {
            out.push(Row { keys: chars("qwertyuiop", shift), left: 5 });
            out.push(Row { keys: chars("asdfghjkl", shift), left: 5 });
            // landscape: 5 units per half, so Shift shrinks and Backspace grows
            let (sh, bs) = if landscape { (1.0, 2.0) } else { (1.5, 1.5) };
            let mut r = vec![sp(Special::Shift, sh)];
            r.extend(chars("zxcvbnm", shift));
            r.push(sp(Special::Backspace, bs));
            out.push(Row { keys: r, left: 5 });
            out.push(bottom(sp(Special::Page(PageId::Sym), 1.5), sp(Special::ExtraRow, 1.0), landscape, true));
        }
        PageId::Sym => {
            out.push(Row { keys: chars("1234567890", false), left: 5 });
            out.push(Row { keys: chars("@#$%&-+()/", false), left: 5 });
            let (sh, bs) = if landscape { (1.0, 2.0) } else { (1.5, 1.5) };
            let mut r = vec![sp(Special::Page(PageId::More), sh)];
            r.extend(chars("*\"':;!?", false));
            r.push(sp(Special::Backspace, bs));
            out.push(Row { keys: r, left: 5 });
            out.push(bottom(sp(Special::Page(PageId::Abc), 1.5), ch(',', false), landscape, false));
        }
        PageId::More => {
            out.push(Row { keys: chars("~`|\\<>{}[]", false), left: 5 });
            out.push(Row { keys: chars("^_=éèêàçù€", false), left: 5 });
            let (sh, bs) = if landscape { (1.0, 2.0) } else { (1.5, 1.5) };
            let mut r = vec![sp(Special::Page(PageId::Sym), sh)];
            r.extend(chars("ëïôâî£°", false));
            r.push(sp(Special::Backspace, bs));
            out.push(Row { keys: r, left: 5 });
            out.push(bottom(sp(Special::Page(PageId::Abc), 1.5), ch(',', false), landscape, false));
        }
    }
    out
}

/// Lays out `page` in a `width` x `height` keyboard.
pub fn build(page: PageId, shift: bool, extra_row: bool, width: f32, height: f32, landscape: bool) -> Layout {
    let rows = rows(page, shift, extra_row, landscape);
    let n = rows.len() as f32;
    let key_h = (height - 2.0 * PAD - GAP * (n - 1.0)) / n;
    let split = if landscape { SPLIT * width } else { 0.0 };
    // A row is 10 units (5 per half in landscape); a key of span s is s units + (s-1) gaps.
    let units = if landscape { 5.0 } else { 10.0 };
    let block = if landscape { (width - 2.0 * PAD - split) / 2.0 } else { width - 2.0 * PAD };
    let unit = (block - GAP * (units - 1.0)) / units;
    let span = |d: &KeyDef| unit * d.width + GAP * (d.width - 1.0);
    let run = |ks: &[KeyDef]| -> f32 {
        ks.iter().map(|d| span(d)).sum::<f32>() + GAP * (ks.len().saturating_sub(1)) as f32
    };

    let mut keys = Vec::new();
    for (r, row) in rows.into_iter().enumerate() {
        let y = PAD + r as f32 * (key_h + GAP);
        let mut place = |ks: &[KeyDef], mut x: f32, keys: &mut Vec<KeyRect>| {
            for d in ks {
                let w = span(d);
                keys.push(KeyRect { id: keys.len(), def: d.clone(), x, y, w, h: key_h });
                x += w + GAP;
            }
        };
        if landscape {
            let (l, rt) = row.keys.split_at(row.left);
            // left half hugs the middle gap, right half starts at it
            let left_end = PAD + block;
            place(l, left_end - run(l), &mut keys);
            place(rt, left_end + split, &mut keys);
        } else {
            let w = run(&row.keys);
            place(&row.keys, PAD + (block - w) / 2.0, &mut keys);
        }
    }
    Layout { keys, width, height }
}

impl Layout {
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
            for row in rows(page, shift, false, false) {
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

    fn abc(landscape: bool) -> Layout {
        if landscape {
            build(PageId::Abc, false, false, 1706.0, 355.0, true)
        } else {
            build(PageId::Abc, false, false, 1066.0, 333.0, false)
        }
    }

    fn key(l: &Layout, c: char) -> KeyRect {
        l.keys
            .iter()
            .find(|k| matches!(k.def.main, KeyAction::Char(ch) if ch == c))
            .unwrap()
            .clone()
    }

    fn rows(l: &Layout) -> usize {
        l.keys.iter().map(|k| k.y.round() as i32).collect::<BTreeSet<_>>().len()
    }

    #[test]
    fn height_is_a_third_in_landscape() {
        assert_eq!(keyboard_height(1706.0, 1066.0), 355.0);
    }

    #[test]
    fn height_is_five_sixteenths_of_width_in_portrait() {
        assert_eq!(keyboard_height(1066.0, 1706.0), 333.0);
    }

    #[test]
    fn abc_has_four_rows_and_q_top_left() {
        let l = abc(true);
        let q = key(&l, 'q');
        assert!(q.x < 20.0 && q.y < 20.0, "q at {},{}", q.x, q.y);
        assert_eq!(rows(&l), 4);
    }

    #[test]
    fn landscape_splits_between_t_and_y() {
        let l = abc(true);
        let (t, y) = (key(&l, 't'), key(&l, 'y'));
        assert!(y.x - (t.x + t.w) >= 0.12 * 1706.0 - 1.0, "gap {}", y.x - (t.x + t.w));
    }

    #[test]
    fn portrait_has_no_split() {
        let l = abc(false);
        let (t, y) = (key(&l, 't'), key(&l, 'y'));
        assert!((y.x - (t.x + t.w) - GAP).abs() < 0.5, "gap {}", y.x - (t.x + t.w));
    }

    #[test]
    fn keys_stay_inside_the_keyboard() {
        let mut all = Vec::new();
        for p in [PageId::Abc, PageId::Sym, PageId::More] {
            for extra in [false, true] {
                all.push(build(p, false, extra, 1706.0, 355.0, true));
                all.push(build(p, false, extra, 1066.0, 333.0, false));
            }
        }
        for l in all {
            for k in &l.keys {
                assert!(k.x >= 0.0 && k.y >= 0.0, "{:?}", k.def.label);
                assert!(k.x + k.w <= l.width + 0.5 && k.y + k.h <= l.height + 0.5, "{:?}", k.def.label);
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
    fn extra_row_adds_a_fifth_row_on_top() {
        let l = build(PageId::Abc, false, true, 1706.0, 355.0, true);
        assert_eq!(rows(&l), 5);
        let ctrl = l.keys.iter().find(|k| k.def.main == KeyAction::Special(Special::Ctrl)).unwrap();
        assert!(l.keys.iter().all(|k| k.y >= ctrl.y - 0.5));
    }

    #[test]
    fn shift_uppercases_labels_and_accents() {
        let l = build(PageId::Abc, true, false, 1706.0, 355.0, true);
        let e = key(&l, 'E');
        assert_eq!(e.def.label, "E");
        assert_eq!(e.def.accents[0], 'É');
    }

    #[test]
    fn secondary_and_accents_on_letters() {
        let l = abc(true);
        assert_eq!(key(&l, 'w').def.secondary, Some('2'));
        assert_eq!(key(&l, 'e').def.accents, vec!['é', 'è', 'ê', 'ë']);
        assert_eq!(key(&l, 'g').def.accents, Vec::<char>::new());
    }

    #[test]
    fn landscape_space_is_split_in_two_space_keys() {
        let l = abc(true);
        let n = l.keys.iter().filter(|k| k.def.main == KeyAction::Special(Special::Space)).count();
        assert_eq!(n, 2);
        assert_eq!(
            abc(false).keys.iter().filter(|k| k.def.main == KeyAction::Special(Special::Space)).count(),
            1
        );
    }

    #[test]
    fn symbol_pages_have_a_way_back() {
        for p in [PageId::Sym, PageId::More] {
            let l = build(p, false, false, 1706.0, 355.0, true);
            assert!(l.keys.iter().any(|k| k.def.main == KeyAction::Special(Special::Page(PageId::Abc))));
            assert_eq!(rows(&l), 4);
        }
    }

    #[test]
    fn every_char_lists_all_typable_characters() {
        let cs = all_chars();
        for c in ['q', 'Q', '1', '@', 'é', 'É', '€', '~', 'ç', 'Ç'] {
            assert!(cs.contains(&c), "missing {c}");
        }
    }
}
