//! Renders keyboard pages to PNG files for a visual check.
use kyo_osk::gesture::Feedback;
use kyo_osk::layout::{build, keyboard_height, KeyAction, PageId};
use kyo_osk::render::Renderer;
use kyo_osk::theme::Theme;
use std::path::PathBuf;

fn main() {
    let out = PathBuf::from(std::env::args().nth(1).unwrap_or("/tmp".into()));
    let home = PathBuf::from(std::env::var("HOME").unwrap());
    let theme = Theme::load(&home.join(".local/state/quickshell/lock-colors.json"));
    let mut r = Renderer::new(&home.join(".local/share/fonts/surface/Manrope[wght].ttf"));
    for (name, w, h, land) in [("land", 1706.7, 1066.7, true), ("port", 1066.7, 1706.7, false)] {
        let kh = keyboard_height(w, h);
        let head = (kh * 0.36).round();
        for (pname, page, extra) in [("abc", PageId::Abc, false), ("sym", PageId::Sym, false), ("more", PageId::More, false), ("extra", PageId::Abc, true)] {
            let l = build(page, false, extra, w, kh, land);
            let g = l.keys.iter().find(|k| k.def.main == KeyAction::Char('g')).map(|k| k.id);
            let e = l.keys.iter().find(|k| k.def.main == KeyAction::Char('e')).map(|k| k.id);
            let (pressed, fb) = match (pname, g, e) {
                ("abc", Some(g), _) => (vec![g], Some(Feedback::Pressed(g))),
                ("extra", _, Some(e)) => (vec![e], Some(Feedback::Accents(e, vec!['é', 'è', 'ê', 'ë'], 1))),
                _ => (vec![], None),
            };
            let pm = r.draw(&l, &pressed, fb.as_ref(), &theme, 1.5, head);
            pm.save_png(out.join(format!("{name}-{pname}.png"))).unwrap();
        }
    }
}
