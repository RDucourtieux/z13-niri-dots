//! Temporary entry point (Task 5): plumbing check only.
//!   kyo-osk --show               shows a plain bar
//!   kyo-osk --tablet on          shows on text-field focus, hides on blur
//!   kyo-osk --type-test TEXT     types TEXT through the virtual keyboard after 2 s
mod wl;

use calloop::{timer::{TimeoutAction, Timer}, EventLoop};
use calloop_wayland_source::WaylandSource;
use kyo_osk::route::Sink;
use std::time::Duration;
use wayland_client::{globals::registry_queue_init, Connection};
use wl::{App, Input};

fn main() -> anyhow::Result<()> {
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("info")).init();
    let args: Vec<String> = std::env::args().collect();
    let flag = |f: &str| args.iter().position(|a| a == f).and_then(|i| args.get(i + 1)).cloned();
    let show = args.iter().any(|a| a == "--show");
    let tablet = flag("--tablet").as_deref() == Some("on");
    let type_test = flag("--type-test");

    let conn = Connection::connect_to_env()?;
    let (globals, queue) = registry_queue_init::<App>(&conn)?;
    let qh = queue.handle();
    let keymap = kyo_osk::keymap::Keymap::build(&kyo_osk::layout::all_chars());
    let mut app = App::new(&globals, &qh, keymap)?;

    let mut event_loop: EventLoop<App> = EventLoop::try_new()?;
    WaylandSource::new(conn.clone(), queue).insert(event_loop.handle()).map_err(|e| anyhow::anyhow!("{e}"))?;
    if let Some(text) = type_test {
        event_loop
            .handle()
            .insert_source(Timer::from_duration(Duration::from_secs(2)), move |_, _, app: &mut App| {
                let km = kyo_osk::keymap::Keymap::build(&kyo_osk::layout::all_chars());
                for c in text.chars() {
                    if let Some(code) = km.code_for_char(c) {
                        app.key(code);
                    }
                }
                log::info!("typed {text:?} through the virtual keyboard");
                TimeoutAction::Drop
            })
            .map_err(|e| anyhow::anyhow!("{e}"))?;
    }

    let mut shown_once = false;
    loop {
        event_loop.dispatch(Some(Duration::from_millis(100)), &mut app)?;
        if show && !shown_once && app.screen.0 > 0.0 {
            shown_once = true;
            app.set_visible(&qh, true);
        }
        while let Some(ev) = app.queue.pop_front() {
            log::info!("{ev:?}");
            match ev {
                Input::Activate if tablet => app.set_visible(&qh, true),
                Input::Deactivate if !show => app.set_visible(&qh, false),
                Input::Redraw => {
                    let (pw, ph) = app.buffer_size();
                    let mut px = vec![0u8; (pw * ph * 4) as usize];
                    let head = (app.headroom * app.scale()) as u32;
                    for (i, p) in px.chunks_exact_mut(4).enumerate() {
                        if i as u32 / pw >= head {
                            p.copy_from_slice(&[0x2c, 0x29, 0x2f, 0xff]);
                        }
                    }
                    app.present(&px, pw, ph);
                }
                _ => {}
            }
        }
        conn.flush()?;
    }
}
