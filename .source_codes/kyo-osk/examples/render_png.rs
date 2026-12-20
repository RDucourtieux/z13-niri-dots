//! Renders keyboard pages to PNG files for a visual check.
use kyo_osk::gesture::Feedback;
use kyo_osk::layout::{build, keyboard_height, KeyAction, PageId, Shape};
use kyo_osk::render::Renderer;
use kyo_osk::theme::Theme;
use std::path::PathBuf;

fn main() {
    let out = PathBuf::from(std::env::args().nth(1).unwrap_or("/tmp".into()));
    let home = PathBuf::from(std::env::var("HOME").unwrap());
    let theme = Theme::load(&home.join(".local/state/quickshell/lock-colors.json"));
    let mut r = Renderer::new(&home.join(".local/share/fonts/surface/Manrope[wght].ttf"));
    let full = Shape::default();
    let pages = [
        ("abc", PageId::Abc, full),
        ("sym", PageId::Sym, full),
        ("more", PageId::More, full),
        ("extra", PageId::Abc, Shape { extra_row: true, ..full }),
        ("numbers", PageId::Abc, Shape { number_row: true, ..full }),
        ("split", PageId::Abc, Shape { split: true, ..full }),
    ];
    for (name, w, h, land) in [("land", 1706.7, 1066.7, true), ("port", 1066.7, 1706.7, false)] {
        let kh = keyboard_height(w, h, 1.0);
        let head = (kh * 0.36).round();
        for (pname, page, shape) in pages {
            if shape.split && !land {
                continue;
            }
            let l = build(page, false, shape, w, kh);
            let find = |c: char| l.keys.iter().find(|k| k.def.main == KeyAction::Char(c)).map(|k| k.id);
            let (pressed, fb) = match (pname, find('g'), find('e'), find('.')) {
                ("abc", Some(g), ..) => (vec![g], Some(Feedback::Pressed(g))),
                ("extra", _, Some(e), _) => (vec![e], Some(Feedback::Accents(e, vec!['é', 'è', 'ê', 'ë'], 1))),
                ("numbers", .., Some(p)) => (vec![p], Some(Feedback::Accents(p, l.keys[p].def.accents.clone(), 3))),
                _ => (vec![], None),
            };
            let pm = r.draw(&l, &pressed, fb.as_ref(), &theme, 1.5, head);
            pm.save_png(out.join(format!("{name}-{pname}.png"))).unwrap();
        }
    }
}
