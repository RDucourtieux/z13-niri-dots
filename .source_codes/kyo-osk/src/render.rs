//! Draws the keyboard into a pixmap: keys, loupe and accent popup.
//!
//! Everything is laid out in logical pixels; `scale` only multiplies the
//! final transform, so glyph outlines stay vector until rasterised.

use crate::gesture::Feedback;
use crate::layout::{KeyAction, KeyRect, Layout, Special, GAP};
use crate::theme::Theme;
use skrifa::instance::{Location, Size};
use skrifa::outline::{DrawSettings, OutlinePen};
use skrifa::{FontRef, GlyphId, MetadataProvider};
use std::collections::HashMap;
use std::path::Path;
use tiny_skia::{Color, FillRule, Paint, Path as SkPath, PathBuilder, Pixmap, Transform};

const KEY_RADIUS: f32 = 10.0;
const TOP_RADIUS: f32 = 16.0;
const LABEL_PX: f32 = 22.0;
const SPECIAL_PX: f32 = 18.0;
const SECONDARY_PX: f32 = 12.0;
const LOUPE_PX: f32 = 34.0;
const LOUPE_GROW: f32 = 1.3;
const SURFACE_ALPHA: f32 = 0.92;
const WEIGHT: f32 = 500.0;
/// Glyphs Manrope lacks; the fallback font is picked to cover them.
const SYMBOLS: &str = "21e7 21ea 232b 23ce 25be 22ef";

struct Font {
    data: Vec<u8>,
    location: Location,
}

#[derive(Clone)]
struct Glyph {
    /// Outline in px at the cached size, y pointing down, origin on the baseline.
    path: Option<SkPath>,
    advance: f32,
}

pub struct Renderer {
    fonts: Vec<Font>,
    glyphs: HashMap<(char, u32), Option<Glyph>>,
    /// Caps lock: the Shift key shows ⇪ instead of ⇧.
    pub caps: bool,
}

impl Renderer {
    /// Loads the label font, plus a fallback for the arrow and key symbols.
    pub fn new(font_path: &Path) -> Self {
        let mut fonts = Vec::new();
        for p in [Some(font_path.to_path_buf()), fallback_font()].into_iter().flatten() {
            match std::fs::read(&p) {
                Ok(data) if FontRef::new(&data).is_ok() => {
                    let location = FontRef::new(&data).unwrap().axes().location([("wght", WEIGHT)]);
                    fonts.push(Font { data, location });
                }
                _ => log::warn!("font {} unusable", p.display()),
            }
        }
        Renderer { fonts, glyphs: HashMap::new(), caps: false }
    }

    pub fn draw(&mut self, l: &Layout, pressed: &[usize], overlay: Option<&Feedback>, theme: &Theme, scale: f32, headroom: f32) -> Pixmap {
        let pw = (l.width * scale).round().max(1.0) as u32;
        let ph = ((l.height + headroom) * scale).round().max(1.0) as u32;
        let mut pm = Pixmap::new(pw, ph).expect("pixmap size");
        let ts = Transform::from_scale(scale, scale);

        let mut bg = theme.surface;
        bg.set_alpha(bg.alpha() * SURFACE_ALPHA);
        fill(&mut pm, &rrect(0.0, headroom, l.width, l.height, [TOP_RADIUS, TOP_RADIUS, 0.0, 0.0]), bg, ts);

        for k in &l.keys {
            let down = pressed.contains(&k.id);
            let (face, ink) = if down { (theme.accent, theme.on_accent) } else { (theme.item, theme.ink) };
            let y = k.y + headroom;
            fill(&mut pm, &rrect(k.x, y, k.w, k.h, [KEY_RADIUS; 4]), face, ts);
            let special = matches!(k.def.main, KeyAction::Special(_));
            let label = self.label(k);
            let (px, ink) = if special { (SPECIAL_PX, if down { theme.on_accent } else { theme.ink_soft }) } else { (LABEL_PX, ink) };
            self.text_centred(&mut pm, &label, k.x + k.w / 2.0, y + k.h / 2.0, px, ink, ts);
            if let Some(c) = k.def.secondary {
                let w = self.advance(&c.to_string(), SECONDARY_PX);
                let col = if down { theme.on_accent } else { theme.ink_faint };
                self.text(&mut pm, &c.to_string(), k.x + k.w - 7.0 - w, y + 6.0 + self.cap(SECONDARY_PX), SECONDARY_PX, col, ts);
            }
        }

        match overlay {
            Some(Feedback::Pressed(id)) => {
                if let Some(k) = l.keys.iter().find(|k| k.id == *id && matches!(k.def.main, KeyAction::Char(_))) {
                    let (w, h) = (k.w * LOUPE_GROW, k.h * LOUPE_GROW);
                    let x = (k.x + k.w / 2.0 - w / 2.0).clamp(0.0, (l.width - w).max(0.0));
                    let y = (k.y + headroom - h).max(0.0);
                    fill(&mut pm, &rrect(x, y, w, h, [KEY_RADIUS * 1.4; 4]), theme.accent, ts);
                    let label = k.def.label.clone();
                    self.text_centred(&mut pm, &label, x + w / 2.0, y + h / 2.0, LOUPE_PX, theme.on_accent, ts);
                }
            }
            Some(Feedback::Accents(id, choices, sel)) => {
                let boxes = popup_rects(l, *id, choices.len(), headroom);
                if let Some(first) = boxes.first() {
                    // boxes may run leftwards: the plate spans the leftmost to the rightmost
                    let lo = boxes.iter().map(|b| b.0).fold(f32::MAX, f32::min);
                    let hi = boxes.iter().map(|b| b.0 + b.2).fold(f32::MIN, f32::max);
                    let m = GAP;
                    let plate = rrect(lo - m, first.1 - m, hi - lo + 2.0 * m, first.3 + 2.0 * m, [KEY_RADIUS + m; 4]);
                    fill(&mut pm, &plate, theme.surface, ts);
                }
                for (i, (b, c)) in boxes.iter().zip(choices).enumerate() {
                    let (face, ink) = if i == *sel { (theme.accent, theme.on_accent) } else { (theme.item, theme.ink) };
                    fill(&mut pm, &rrect(b.0, b.1, b.2, b.3, [KEY_RADIUS; 4]), face, ts);
                    self.text_centred(&mut pm, &c.to_string(), b.0 + b.2 / 2.0, b.1 + b.3 / 2.0, LABEL_PX, ink, ts);
                }
            }
            _ => {}
        }
        pm
    }

    fn label(&self, k: &KeyRect) -> String {
        match k.def.main {
            KeyAction::Special(Special::Shift) if self.caps => "⇪".into(),
            _ => k.def.label.clone(),
        }
    }

    fn glyph(&mut self, c: char, px: f32) -> Option<Glyph> {
        let key = (c, (px * 4.0) as u32);
        if let Some(g) = self.glyphs.get(&key) {
            return g.clone();
        }
        let g = self.fonts.iter().find_map(|f| outline(f, c, px));
        self.glyphs.insert(key, g.clone());
        g
    }

    fn advance(&mut self, s: &str, px: f32) -> f32 {
        s.chars().filter_map(|c| self.glyph(c, px)).map(|g| g.advance).sum()
    }

    /// Cap height in px, for centring labels on the key.
    fn cap(&self, px: f32) -> f32 {
        self.fonts
            .first()
            .and_then(|f| {
                let font = FontRef::new(&f.data).ok()?;
                font.metrics(Size::new(px), &f.location).cap_height
            })
            .unwrap_or(px * 0.7)
    }

    fn text_centred(&mut self, pm: &mut Pixmap, s: &str, cx: f32, cy: f32, px: f32, col: Color, ts: Transform) {
        let w = self.advance(s, px);
        let base = cy + self.cap(px) / 2.0;
        self.text(pm, s, cx - w / 2.0, base, px, col, ts);
    }

    fn text(&mut self, pm: &mut Pixmap, s: &str, x: f32, baseline: f32, px: f32, col: Color, ts: Transform) {
        let mut pen = x;
        for c in s.chars() {
            let Some(g) = self.glyph(c, px) else { continue };
            if let Some(path) = &g.path {
                fill(pm, path, col, ts.pre_translate(pen, baseline));
            }
            pen += g.advance;
        }
    }
}

/// Boxes of the accent popup in pixmap logical coordinates: (x, y, w, h).
/// One box per choice, in a row just above the key (see Layout::popup_boxes).
pub fn popup_rects(l: &Layout, key: usize, n: usize, headroom: f32) -> Vec<(f32, f32, f32, f32)> {
    let Some(k) = l.keys.iter().find(|k| k.id == key) else { return Vec::new() };
    if n == 0 {
        return Vec::new();
    }
    let (w, xs) = l.popup_boxes(k.id, n);
    let y = (k.y + headroom - GAP * 2.0 - k.h).max(GAP);
    xs.into_iter().map(|x| (x, y, w, k.h)).collect()
}

fn fallback_font() -> Option<std::path::PathBuf> {
    let out = std::process::Command::new("fc-match")
        .args(["-f", "%{file}", &format!("sans-serif:charset={SYMBOLS}")])
        .output()
        .ok()?;
    let p = String::from_utf8(out.stdout).ok()?;
    (!p.is_empty()).then(|| p.into())
}

fn outline(f: &Font, c: char, px: f32) -> Option<Glyph> {
    let font = FontRef::new(&f.data).ok()?;
    let gid: GlyphId = font.charmap().map(c)?;
    if gid.to_u32() == 0 {
        return None;
    }
    let advance = font.glyph_metrics(Size::new(px), &f.location).advance_width(gid).unwrap_or(0.0);
    let glyph = font.outline_glyphs().get(gid)?;
    let mut pen = Pen(PathBuilder::new());
    glyph.draw(DrawSettings::unhinted(Size::new(px), &f.location), &mut pen).ok()?;
    Some(Glyph { path: pen.0.finish(), advance })
}

/// skrifa pen that flips y into tiny-skia's downward axis.
struct Pen(PathBuilder);

impl OutlinePen for Pen {
    fn move_to(&mut self, x: f32, y: f32) {
        self.0.move_to(x, -y);
    }
    fn line_to(&mut self, x: f32, y: f32) {
        self.0.line_to(x, -y);
    }
    fn quad_to(&mut self, cx0: f32, cy0: f32, x: f32, y: f32) {
        self.0.quad_to(cx0, -cy0, x, -y);
    }
    fn curve_to(&mut self, cx0: f32, cy0: f32, cx1: f32, cy1: f32, x: f32, y: f32) {
        self.0.cubic_to(cx0, -cy0, cx1, -cy1, x, -y);
    }
    fn close(&mut self) {
        self.0.close();
    }
}

fn fill(pm: &mut Pixmap, path: &SkPath, col: Color, ts: Transform) {
    let mut paint = Paint::default();
    paint.set_color(col);
    paint.anti_alias = true;
    pm.fill_path(path, &paint, FillRule::Winding, ts, None);
}

/// Rounded rectangle; radii in order top-left, top-right, bottom-right, bottom-left.
fn rrect(x: f32, y: f32, w: f32, h: f32, r: [f32; 4]) -> SkPath {
    const K: f32 = 0.552_284_8;
    let lim = (w.min(h) / 2.0).max(0.0);
    let [tl, tr, br, bl] = r.map(|v| v.min(lim));
    let mut p = PathBuilder::new();
    p.move_to(x + tl, y);
    p.line_to(x + w - tr, y);
    p.cubic_to(x + w - tr + tr * K, y, x + w, y + tr - tr * K, x + w, y + tr);
    p.line_to(x + w, y + h - br);
    p.cubic_to(x + w, y + h - br + br * K, x + w - br + br * K, y + h, x + w - br, y + h);
    p.line_to(x + bl, y + h);
    p.cubic_to(x + bl - bl * K, y + h, x, y + h - bl + bl * K, x, y + h - bl);
    p.line_to(x, y + tl);
    p.cubic_to(x, y + tl - tl * K, x + tl - tl * K, y, x + tl, y);
    p.close();
    p.finish().unwrap_or_else(|| PathBuilder::from_rect(tiny_skia::Rect::from_xywh(x, y, 1.0, 1.0).unwrap()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::layout::{build, KeyAction, PageId, Shape};

    fn font() -> std::path::PathBuf {
        std::path::PathBuf::from(std::env::var("HOME").unwrap()).join(".local/share/fonts/surface/Manrope[wght].ttf")
    }

    fn near(px: tiny_skia::PremultipliedColorU8, c: tiny_skia::Color) -> bool {
        let c = c.to_color_u8();
        [(px.red(), c.red()), (px.green(), c.green()), (px.blue(), c.blue())]
            .iter()
            .all(|(a, b)| (*a as i32 - *b as i32).abs() <= 2)
    }

    #[test]
    fn pressed_key_is_drawn_in_accent() {
        let l = build(PageId::Abc, false, Shape::default(), 1000.0, 300.0);
        let g = l.keys.iter().find(|k| k.def.main == KeyAction::Char('g')).unwrap();
        let theme = Theme::default();
        let headroom = 100.0;
        let pm = Renderer::new(&font()).draw(&l, &[g.id], None, &theme, 1.0, headroom);
        let px = pm.pixel((g.x + 4.0) as u32, (g.y + headroom + 4.0) as u32).unwrap();
        assert!(near(px, theme.accent), "{px:?}");
        let h = l.keys.iter().find(|k| k.def.main == KeyAction::Char('h')).unwrap();
        let px = pm.pixel((h.x + 4.0) as u32, (h.y + headroom + 4.0) as u32).unwrap();
        assert!(near(px, theme.item), "{px:?}");
    }

    #[test]
    fn headroom_is_transparent() {
        let l = build(PageId::Abc, false, Shape::default(), 1000.0, 300.0);
        let pm = Renderer::new(&font()).draw(&l, &[], None, &Theme::default(), 1.0, 100.0);
        assert_eq!(pm.pixel(10, 5).unwrap().alpha(), 0);
        assert_eq!(pm.width(), 1000);
        assert_eq!(pm.height(), 400);
    }

    #[test]
    fn scale_multiplies_the_pixmap() {
        let l = build(PageId::Abc, false, Shape::default(), 1000.0, 300.0);
        let pm = Renderer::new(&font()).draw(&l, &[], None, &Theme::default(), 1.5, 100.0);
        assert_eq!((pm.width(), pm.height()), (1500, 600));
    }

    #[test]
    fn loupe_sits_in_the_headroom_above_the_key() {
        let l = build(PageId::Abc, false, Shape::default(), 1000.0, 300.0);
        let g = l.keys.iter().find(|k| k.def.main == KeyAction::Char('g')).unwrap();
        let theme = Theme::default();
        let headroom = 100.0;
        let pm = Renderer::new(&font()).draw(&l, &[g.id], Some(&Feedback::Pressed(g.id)), &theme, 1.0, headroom);
        // g is on row 2: the loupe reaches above the keys area, centred on g.
        let px = pm.pixel((g.x + g.w / 2.0) as u32, (headroom - 4.0) as u32).unwrap();
        assert_eq!(px.alpha(), 255);
    }

    #[test]
    fn accent_popup_highlights_the_selected_choice() {
        let l = build(PageId::Abc, false, Shape::default(), 1000.0, 300.0);
        let e = l.keys.iter().find(|k| k.def.main == KeyAction::Char('e')).unwrap();
        let theme = Theme::default();
        let headroom = 100.0;
        let fb = Feedback::Accents(e.id, vec!['é', 'è', 'ê', 'ë'], 0);
        let pm = Renderer::new(&font()).draw(&l, &[e.id], Some(&fb), &theme, 1.0, headroom);
        let r = popup_rects(&l, e.id, 4, headroom);
        let px = pm.pixel((r[0].0 + 3.0) as u32, (r[0].1 + r[0].3 / 2.0) as u32).unwrap();
        assert!(near(px, theme.accent), "{px:?}");
        let px = pm.pixel((r[1].0 + 3.0) as u32, (r[1].1 + r[1].3 / 2.0) as u32).unwrap();
        assert!(near(px, theme.item), "{px:?}");
    }

    #[test]
    fn leftward_popup_sits_on_one_plate() {
        let l = build(PageId::Abc, false, Shape::default(), 1000.0, 300.0);
        let p = l.keys.iter().find(|k| k.def.main == KeyAction::Char('.')).unwrap();
        let theme = Theme::default();
        let headroom = 100.0;
        let choices = p.def.accents.clone();
        let fb = Feedback::Accents(p.id, choices.clone(), 0);
        let pm = Renderer::new(&font()).draw(&l, &[p.id], Some(&fb), &theme, 1.0, headroom);
        let r = popup_rects(&l, p.id, choices.len(), headroom);
        assert!(r[1].0 < r[0].0, "the period's popup grows leftwards");
        // every gap between boxes is plate
        for w in r.windows(2) {
            let x = w[1].0 + w[1].2 + GAP / 2.0;
            let px = pm.pixel(x as u32, (w[1].1 + w[1].3 / 2.0) as u32).unwrap();
            assert!(near(px, theme.surface) && px.alpha() > 200, "gap at {x}: {px:?}");
        }
    }
}
