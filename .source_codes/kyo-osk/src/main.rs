//! kyo-osk: touch keyboard for niri.
//!
//!   kyo-osk [--tablet on|off]    runs the keyboard
//!   kyo-osk msg <command…>       sends show | hide | toggle | tablet on | tablet off
mod audio;
mod wl;

use anyhow::{anyhow, Context};
use calloop::generic::Generic;
use calloop::signals::{Signal, Signals};
use calloop::{EventLoop, Interest, Mode, PostAction};
use calloop_wayland_source::WaylandSource;
use kyo_osk::gesture::{Action, Feedback, Gestures};
use kyo_osk::ipc;
use kyo_osk::keymap::Keymap;
use kyo_osk::layout::{self, KeyAction, Layout, PageId, Shape, Special};
use kyo_osk::render::Renderer;
use kyo_osk::route::Router;
use kyo_osk::settings::Settings;
use kyo_osk::theme::Theme;
use kyo_osk::visibility::{Event, Visibility};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime};
use wayland_client::{globals::registry_queue_init, Connection, QueueHandle};
use wl::{App, Input};

const SLIDE: Duration = Duration::from_millis(160);
const FRAME: Duration = Duration::from_millis(8);
const PALETTE_POLL: Duration = Duration::from_secs(2);
/// Second Shift tap within this time turns on caps lock.
const CAPS_TAP: Duration = Duration::from_millis(350);

fn main() -> anyhow::Result<()> {
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("info")).init();
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.first().map(String::as_str) == Some("msg") {
        return msg(&args[1..].join(" "));
    }
    let tablet = match args.iter().position(|a| a == "--tablet").map(|i| args.get(i + 1).map(String::as_str)) {
        None | Some(Some("off")) => false,
        Some(Some("on")) => true,
        _ => return Err(anyhow!("usage: kyo-osk [--tablet on|off] | kyo-osk msg <command>")),
    };
    run(tablet)
}

/// Client side of the socket: one line out, one line back.
fn msg(cmd: &str) -> anyhow::Result<()> {
    if ipc::parse(cmd).is_none() {
        return Err(anyhow!("unknown command {cmd:?} (show, hide, toggle, tablet on, tablet off)"));
    }
    let path = ipc::runtime_dir().join(ipc::SOCKET);
    let mut s = UnixStream::connect(&path).with_context(|| format!("no keyboard running ({})", path.display()))?;
    s.set_read_timeout(Some(Duration::from_secs(1)))?;
    writeln!(s, "{cmd}")?;
    let mut reply = String::new();
    BufReader::new(s).read_line(&mut reply)?;
    if reply.trim() != "ok" {
        return Err(anyhow!("keyboard answered {:?}", reply.trim()));
    }
    Ok(())
}

/// Binds the control socket, refusing to start twice.
fn listen(path: &Path) -> anyhow::Result<UnixListener> {
    if UnixStream::connect(path).is_ok() {
        return Err(anyhow!("kyo-osk is already running ({})", path.display()));
    }
    let _ = std::fs::remove_file(path);
    let l = UnixListener::bind(path).with_context(|| format!("bind {}", path.display()))?;
    l.set_nonblocking(true)?;
    Ok(l)
}

/// Monotonic ms, the clock wl_touch times use.
fn now_ms() -> u32 {
    let t = rustix::time::clock_gettime(rustix::time::ClockId::Monotonic);
    (t.tv_sec as u64 * 1000 + t.tv_nsec as u64 / 1_000_000) as u32
}

fn mtime(p: &Path) -> Option<SystemTime> {
    std::fs::metadata(p).and_then(|m| m.modified()).ok()
}

/// Manrope, as fontconfig finds it.
fn font_path(home: &Path) -> PathBuf {
    std::process::Command::new("fc-match")
        .args(["-f", "%{file}", "Manrope"])
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .filter(|p| !p.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".local/share/fonts/surface/Manrope[wght].ttf"))
}

/// Slide in progress: when it started, and whether it shows (else hides).
struct Slide {
    start: Instant,
    showing: bool,
}

/// Everything the keyboard knows besides Wayland.
struct Kbd {
    qh: QueueHandle<App>,
    vis: Visibility,
    gestures: Gestures,
    router: Router,
    keymap: Keymap,
    renderer: Renderer,
    theme: Theme,
    palette: PathBuf,
    palette_mtime: Option<SystemTime>,
    palette_checked: Instant,
    settings: Settings,
    settings_path: PathBuf,
    settings_mtime: Option<SystemTime>,
    clicker: audio::Clicker,
    runtime: PathBuf,

    page: PageId,
    shift: bool,
    caps: bool,
    last_shift: Option<Instant>,
    extra_row: bool,
    layout: Layout,
    pressed: Vec<usize>,
    overlay: Option<Feedback>,
    slide: Option<Slide>,
    dirty: bool,
}

impl Kbd {
    fn new(tablet: bool, qh: QueueHandle<App>) -> Self {
        let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
        let palette = home.join(".local/state/quickshell/lock-colors.json");
        let settings_path = Settings::path(&home);
        Kbd {
            qh,
            vis: Visibility::new(tablet),
            gestures: Gestures::new(),
            router: Router::new(),
            keymap: Keymap::build(&layout::all_chars()),
            renderer: Renderer::new(&font_path(&home)),
            theme: Theme::load(&palette),
            palette_mtime: mtime(&palette),
            palette,
            palette_checked: Instant::now(),
            settings: Settings::load(&settings_path),
            settings_mtime: mtime(&settings_path),
            settings_path,
            clicker: audio::Clicker::new(),
            runtime: ipc::runtime_dir(),
            page: PageId::Abc,
            shift: false,
            caps: false,
            last_shift: None,
            extra_row: false,
            layout: Layout { keys: Vec::new(), width: 0.0, height: 0.0 },
            pressed: Vec::new(),
            overlay: None,
            slide: None,
            dirty: true,
        }
    }

    fn rebuild(&mut self, app: &App) {
        let upper = self.shift || self.caps;
        let shape = Shape {
            extra_row: self.extra_row,
            number_row: self.settings.number_row,
            split: self.settings.split && app.landscape(),
        };
        self.layout = layout::build(self.page, upper, shape, app.width(), app.kbd_height);
        self.renderer.caps = self.caps;
        self.dirty = true;
    }

    /// Drops every finger still down (their keys may be gone) and clears the overlay.
    fn release_fingers(&mut self) {
        for f in self.gestures.cancel_all() {
            self.feedback(f);
        }
        self.pressed.clear();
        self.overlay = None;
    }

    fn feedback(&mut self, f: Feedback) {
        match f {
            Feedback::Pressed(k) => {
                self.clicker.click();
                self.pressed.push(k);
                let letter = self.layout.keys.get(k).is_some_and(|k| matches!(k.def.main, KeyAction::Char(_)));
                self.overlay = letter.then_some(Feedback::Pressed(k));
            }
            Feedback::Released(k) => {
                if let Some(i) = self.pressed.iter().position(|p| *p == k) {
                    self.pressed.remove(i);
                }
                if matches!(self.overlay, Some(Feedback::Pressed(o) | Feedback::Accents(o, ..)) if o == k) {
                    self.overlay = None;
                }
            }
            a @ Feedback::Accents(..) => self.overlay = Some(a),
        }
        self.dirty = true;
    }

    fn action(&mut self, a: Action, app: &mut App) {
        log::debug!("action {a:?} (input method {})", app.im_active());
        self.router.set_im_active(app.im_active());
        match a {
            Action::Hide | Action::Special(Special::Hide) => self.event(Event::Hide, app),
            Action::Special(Special::Shift) => {
                let double = self.last_shift.is_some_and(|t| t.elapsed() < CAPS_TAP);
                if self.caps {
                    (self.caps, self.shift) = (false, false);
                } else if self.shift && double {
                    (self.caps, self.shift) = (true, false);
                } else {
                    self.shift = !self.shift;
                }
                self.last_shift = Some(Instant::now());
                self.rebuild(app);
            }
            Action::Special(Special::Page(p)) => {
                self.page = p;
                (self.shift, self.caps) = (false, false);
                self.release_fingers();
                self.rebuild(app);
            }
            Action::Special(Special::ExtraRow) => {
                self.extra_row = !self.extra_row;
                if !self.extra_row {
                    // Ctrl's key is gone: do not leave it latched out of sight
                    self.router.release_all(app);
                }
                self.release_fingers();
                self.rebuild(app);
            }
            a @ Action::Text(_) => {
                self.router.handle(&a, &self.keymap, app);
                if self.shift {
                    self.shift = false;
                    self.rebuild(app);
                }
            }
            a => self.router.handle(&a, &self.keymap, app),
        }
    }

    fn apply(&mut self, (actions, feedback): (Vec<Action>, Vec<Feedback>), app: &mut App) {
        for f in feedback {
            self.feedback(f);
        }
        for a in actions {
            self.action(a, app);
        }
    }

    fn event(&mut self, e: Event, app: &mut App) {
        if matches!(e, Event::Activate | Event::Tap) {
            self.vis.set_taps(ipc::taps_reported(&self.runtime));
        }
        let before = self.vis.visible();
        self.vis.handle(e, now_ms() as u64);
        self.follow_visibility(before, app);
    }

    /// Fires a tap's delayed show when it is due.
    fn tick_visibility(&mut self, app: &mut App) {
        if self.vis.deadline().is_some_and(|d| now_ms() as u64 >= d) {
            let before = self.vis.visible();
            self.vis.tick(now_ms() as u64);
            self.follow_visibility(before, app);
        }
    }

    /// Slides in or out when visibility changed from `before`.
    fn follow_visibility(&mut self, before: bool, app: &mut App) {
        let after = self.vis.visible();
        if before == after {
            return;
        }
        if !after {
            // nothing typed or held once the keyboard starts leaving
            self.release_fingers();
            self.router.release_all(app);
        }
        self.start_slide(after, app);
    }

    fn start_slide(&mut self, showing: bool, app: &mut App) {
        // a slide reversed half-way continues from where it is
        let done = self.slide.as_ref().map_or(1.0, |s| (s.start.elapsed().as_secs_f32() / SLIDE.as_secs_f32()).min(1.0));
        let start = Instant::now() - SLIDE.mul_f32(1.0 - done);
        self.slide = Some(Slide { start, showing });
        if showing && self.settings.sound {
            self.clicker.open();
        }
        if showing && !app.visible() {
            app.recompute_size();
            app.set_offset(app.total_height() as i32, true);
            app.set_visible(&self.qh, true);
            self.rebuild(app);
        }
        ipc::write_state(&self.runtime, showing, app.kbd_height.round() as u32);
    }

    /// Moves the slide one frame on.
    fn step_slide(&mut self, app: &mut App) {
        let Some(s) = &self.slide else { return };
        let p = (s.start.elapsed().as_secs_f32() / SLIDE.as_secs_f32()).min(1.0);
        let eased = 1.0 - (1.0 - p).powi(3);
        let on_screen = if s.showing { eased } else { 1.0 - eased };
        let showing = s.showing;
        app.set_offset(((1.0 - on_screen) * app.total_height()).round() as i32, showing);
        if p >= 1.0 {
            self.slide = None;
            if !showing {
                app.set_visible(&self.qh, false);
                self.clicker.close();
            }
        }
    }

    /// Re-reads the palette and the settings when their files changed.
    fn check_files(&mut self, app: &mut App) {
        if self.palette_checked.elapsed() < PALETTE_POLL {
            return;
        }
        self.palette_checked = Instant::now();
        let m = mtime(&self.settings_path);
        if m != self.settings_mtime {
            self.settings_mtime = m;
            self.settings = Settings::load(&self.settings_path);
            log::info!("settings {:?}", self.settings);
            app.size = self.settings.size;
            if !self.settings.sound {
                self.clicker.close();
            } else if self.vis.visible() {
                self.clicker.open();
            }
            // the keys move: fingers down lose theirs
            self.release_fingers();
            app.resize(); // a new height arrives as a configure, then Redraw
            self.rebuild(app);
        }
        let m = mtime(&self.palette);
        if m != self.palette_mtime {
            self.palette_mtime = m;
            self.theme = Theme::load(&self.palette);
            self.dirty = true;
        }
    }

    fn draw(&mut self, app: &mut App) {
        if !self.dirty || !app.configured() || self.layout.keys.is_empty() {
            return;
        }
        self.dirty = false;
        let mut pressed = self.pressed.clone();
        if self.shift || self.caps {
            pressed.extend(self.layout.keys.iter().filter(|k| k.def.main == KeyAction::Special(Special::Shift)).map(|k| k.id));
        }
        if self.router.ctrl() {
            pressed.extend(self.layout.keys.iter().filter(|k| k.def.main == KeyAction::Special(Special::Ctrl)).map(|k| k.id));
        }
        let pm = self.renderer.draw(&self.layout, &pressed, self.overlay.as_ref(), &self.theme, app.scale(), app.headroom);
        app.present(pm.data(), pm.width(), pm.height());
    }

    fn input(&mut self, ev: Input, app: &mut App) {
        match ev {
            Input::Down { id, x, y, t } => {
                let out = self.gestures.down(id, x, y, t, &self.layout);
                self.apply(out, app);
            }
            Input::Motion { id, x, y, t } => {
                let out = self.gestures.motion(id, x, y, t, &self.layout);
                self.apply(out, app);
            }
            Input::Up { id, t } => {
                let out = self.gestures.up(id, t, &self.layout);
                self.apply(out, app);
            }
            Input::Cancel => self.release_fingers(),
            Input::Activate => self.event(Event::Activate, app),
            Input::Deactivate => self.event(Event::Deactivate, app),
            Input::Command(e) => self.event(e, app),
            Input::Redraw => {
                if app.visible() {
                    // a rotation moves every key: fingers down lose theirs
                    if (self.layout.width, self.layout.height) != (app.width(), app.kbd_height) {
                        self.release_fingers();
                    }
                    self.rebuild(app);
                    if self.vis.visible() {
                        ipc::write_state(&self.runtime, true, app.kbd_height.round() as u32);
                    }
                }
            }
        }
    }
}

fn run(tablet: bool) -> anyhow::Result<()> {
    let conn = Connection::connect_to_env()?;
    let (globals, queue) = registry_queue_init::<App>(&conn)?;
    let qh = queue.handle();
    let mut kbd = Kbd::new(tablet, qh.clone());
    let mut app = App::new(&globals, &qh, kbd.keymap.clone())?;
    app.size = kbd.settings.size;

    let mut event_loop: EventLoop<App> = EventLoop::try_new()?;
    let handle = event_loop.handle();
    WaylandSource::new(conn.clone(), queue).insert(handle.clone()).map_err(|e| anyhow!("{e}"))?;

    let sock = ipc::runtime_dir().join(ipc::SOCKET);
    let listener = listen(&sock)?;
    handle
        .insert_source(Generic::new(listener, Interest::READ, Mode::Level), |_, l, app: &mut App| {
            while let Ok((stream, _)) = l.accept() {
                serve(stream, app);
            }
            Ok(PostAction::Continue)
        })
        .map_err(|e| anyhow!("{e}"))?;

    let stop = std::rc::Rc::new(std::cell::Cell::new(false));
    let stop2 = stop.clone();
    handle
        .insert_source(Signals::new(&[Signal::SIGTERM, Signal::SIGINT])?, move |_, _, _| stop2.set(true))
        .map_err(|e| anyhow!("{e}"))?;

    // from here on, any way out (error, panic) leaves the state files saying hidden
    let _cleanup = Cleanup { runtime: kbd.runtime.clone(), sock: sock.clone() };
    let _ = std::fs::write(kbd.runtime.join(ipc::PID_FILE), std::process::id().to_string());
    ipc::write_state(&kbd.runtime, false, 0);
    log::info!("kyo-osk ready (tablet mode {})", if tablet { "on" } else { "off" });

    while !stop.get() {
        let timeout = if kbd.slide.is_some() {
            FRAME
        } else {
            let next = [kbd.gestures.next_deadline().map(|d| d as u64), kbd.vis.deadline()].into_iter().flatten().min();
            let due = next.map(|d| Duration::from_millis(d.saturating_sub(now_ms() as u64)));
            due.map_or(PALETTE_POLL, |d| d.min(PALETTE_POLL))
        };
        event_loop.dispatch(Some(timeout), &mut app)?;

        while let Some(ev) = app.queue.pop_front() {
            kbd.input(ev, &mut app);
        }
        if kbd.gestures.next_deadline().is_some_and(|d| now_ms() >= d) {
            let out = kbd.gestures.tick(now_ms(), &kbd.layout);
            kbd.apply(out, &mut app);
        }
        kbd.tick_visibility(&mut app);
        kbd.step_slide(&mut app);
        kbd.check_files(&mut app);
        kbd.draw(&mut app);
        conn.flush()?;
    }

    // leave nothing pressed and nothing claiming the screen
    kbd.router.release_all(&mut app);
    app.set_visible(&qh, false);
    conn.flush()?;
    log::info!("stopped");
    Ok(())
}

/// Leaves nothing behind that says a keyboard is on screen: runs on a normal
/// stop, an error return and a panic. (SIGKILL is covered by touchd checking
/// that the pid in PID_FILE is alive.)
struct Cleanup {
    runtime: PathBuf,
    sock: PathBuf,
}

impl Drop for Cleanup {
    fn drop(&mut self) {
        ipc::write_state(&self.runtime, false, 0);
        let _ = std::fs::remove_file(self.runtime.join(ipc::PID_FILE));
        let _ = std::fs::remove_file(&self.sock);
    }
}

/// One client: read its line, queue the command, answer ok or an error.
fn serve(stream: UnixStream, app: &mut App) {
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_read_timeout(Some(Duration::from_millis(200)));
    let mut line = String::new();
    let reply = match BufReader::new(&stream).read_line(&mut line).ok().and_then(|_| ipc::parse(&line)) {
        Some(e) => {
            app.queue.push_back(Input::Command(e));
            "ok"
        }
        None => "error: unknown command",
    };
    let _ = writeln!(&stream, "{reply}");
}
