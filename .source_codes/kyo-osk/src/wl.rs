//! Wayland side: the layer surface, touch input, the input method and the
//! virtual keyboard. Events are queued as `Input` for main.rs to handle.

use std::collections::VecDeque;
use std::io::Write;
use std::os::fd::AsFd;
use std::time::Instant;

use kyo_osk::keymap::Keymap;
use kyo_osk::route::Sink;
use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState, Region},
    delegate_registry,
    dispatch2::Dispatch2,
    output::{OutputHandler, OutputState},
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{touch::TouchHandler, Capability, SeatHandler, SeatState},
    shell::{
        wlr_layer::{Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface, LayerSurfaceConfigure},
        WaylandSurface,
    },
    shm::{slot::SlotPool, Shm, ShmHandler},
};
use wayland_client::{
    globals::GlobalList,
    protocol::{wl_output, wl_seat, wl_shm, wl_surface, wl_touch},
    Connection, Proxy, QueueHandle,
};
use wayland_protocols::wp::fractional_scale::v1::client::{
    wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1,
    wp_fractional_scale_v1::{self, WpFractionalScaleV1},
};
use wayland_protocols::wp::viewporter::client::{wp_viewport::WpViewport, wp_viewporter::WpViewporter};
use wayland_protocols_misc::zwp_input_method_v2::client::{
    zwp_input_method_manager_v2::ZwpInputMethodManagerV2,
    zwp_input_method_v2::{self, ZwpInputMethodV2},
};
use wayland_protocols_misc::zwp_virtual_keyboard_v1::client::{
    zwp_virtual_keyboard_manager_v1::ZwpVirtualKeyboardManagerV1, zwp_virtual_keyboard_v1::ZwpVirtualKeyboardV1,
};

/// The internal screen; the keyboard lives there.
pub const OUTPUT: &str = "eDP-1";

/// What happened, in keys-area coordinates (logical px, top-left of the keys).
#[derive(Debug, Clone, PartialEq)]
pub enum Input {
    Down { id: i32, x: f32, y: f32, t: u32 },
    Motion { id: i32, x: f32, y: f32, t: u32 },
    Up { id: i32, t: u32 },
    Cancel,
    Activate,
    Deactivate,
    /// Output size or scale changed, or the surface got its first configure: redraw.
    Redraw,
    /// A line from the control socket.
    Command(kyo_osk::visibility::Event),
}

struct Shown {
    layer: LayerSurface,
    viewport: Option<WpViewport>,
    /// Kept alive: the compositor sends the preferred scale through it.
    _fractional: Option<WpFractionalScaleV1>,
    width: u32,
    configured: bool,
}

pub struct App {
    registry: RegistryState,
    outputs: OutputState,
    seats: SeatState,
    compositor: CompositorState,
    layer_shell: LayerShell,
    shm: Shm,
    pool: SlotPool,
    viewporter: Option<WpViewporter>,
    fractional_manager: Option<WpFractionalScaleManagerV1>,
    im_manager: Option<ZwpInputMethodManagerV2>,
    vk_manager: Option<ZwpVirtualKeyboardManagerV1>,

    seat: Option<wl_seat::WlSeat>,
    touch: Option<wl_touch::WlTouch>,
    im: Option<ZwpInputMethodV2>,
    im_serial: u32,
    im_pending: Option<bool>,
    im_active: bool,
    /// Text around the cursor: text, cursor, anchor (byte offsets).
    surrounding: Option<(String, u32, u32)>,
    pending_surrounding: Option<(String, u32, u32)>,
    vk: Option<ZwpVirtualKeyboardV1>,
    /// Modifiers the virtual keyboard holds down right now.
    vk_mods: u32,
    keymap: Keymap,
    clock: Instant,

    output: Option<wl_output::WlOutput>,
    /// Logical size of the internal screen.
    pub screen: (f32, f32),
    scale: f64,
    shown: Option<Shown>,
    /// Keys-area height and the transparent headroom above it (loupe, accents).
    pub kbd_height: f32,
    pub headroom: f32,
    /// Height factor from the size setting.
    pub size: f32,
    /// How far the surface sits below its resting place (slide animation), logical px.
    offset: i32,
    /// Whether the surface reserves its band (false while hiding).
    reserving: bool,

    pub queue: VecDeque<Input>,
}

impl App {
    pub fn new(globals: &GlobalList, qh: &QueueHandle<Self>, keymap: Keymap) -> anyhow::Result<Self> {
        let compositor = CompositorState::bind(globals, qh)?;
        let layer_shell = LayerShell::bind(globals, qh)?;
        let shm = Shm::bind(globals, qh)?;
        let pool = SlotPool::new(1 << 22, &shm)?;
        Ok(Self {
            registry: RegistryState::new(globals),
            outputs: OutputState::new(globals, qh),
            seats: SeatState::new(globals, qh),
            compositor,
            layer_shell,
            shm,
            pool,
            viewporter: globals.bind(qh, 1..=1, NoEvents).ok(),
            fractional_manager: globals.bind(qh, 1..=1, NoEvents).ok(),
            im_manager: globals.bind(qh, 1..=1, NoEvents).ok(),
            vk_manager: globals.bind(qh, 1..=1, NoEvents).ok(),
            seat: None,
            touch: None,
            im: None,
            im_serial: 0,
            im_pending: None,
            im_active: false,
            surrounding: None,
            pending_surrounding: None,
            vk: None,
            vk_mods: 0,
            keymap,
            clock: Instant::now(),
            output: None,
            screen: (0.0, 0.0),
            scale: 1.0,
            shown: None,
            kbd_height: 0.0,
            headroom: 0.0,
            size: 1.0,
            offset: 0,
            reserving: true,
            queue: VecDeque::new(),
        })
    }

    pub fn im_active(&self) -> bool {
        self.im_active
    }

    pub fn visible(&self) -> bool {
        self.shown.is_some()
    }

    pub fn landscape(&self) -> bool {
        self.screen.0 > self.screen.1
    }

    /// Keys-area width (logical px), once the compositor told us.
    pub fn width(&self) -> f32 {
        self.shown.as_ref().map(|s| s.width as f32).unwrap_or(self.screen.0)
    }

    pub fn scale(&self) -> f32 {
        self.scale as f32
    }

    /// Whole surface height: keys plus headroom.
    pub fn total_height(&self) -> f32 {
        self.kbd_height + self.headroom
    }

    pub fn configured(&self) -> bool {
        self.shown.as_ref().is_some_and(|s| s.configured)
    }

    /// Slides the surface `px` below its resting place. While `reserving`, the
    /// band windows give up stays at the keyboard height (see slide.rs).
    pub fn set_offset(&mut self, px: i32, reserving: bool) {
        self.offset = px;
        self.reserving = reserving;
        if let Some(s) = &self.shown {
            self.apply_geometry(&s.layer);
            s.layer.wl_surface().commit();
        }
    }

    fn apply_geometry(&self, layer: &LayerSurface) {
        let (margin, zone) = kyo_osk::slide::layer_geometry(self.kbd_height as i32, self.offset, self.reserving);
        layer.set_margin(0, 0, margin, 0);
        layer.set_exclusive_zone(zone);
    }

    pub fn recompute_size(&mut self) {
        let (w, h) = self.screen;
        if w > 0.0 {
            self.kbd_height = kyo_osk::layout::keyboard_height(w, h, self.size);
            self.headroom = (self.kbd_height * 0.36).round();
        }
    }

    /// Shows or hides the keyboard: the layer surface only exists while shown.
    /// A new surface starts at the current `offset` (see `set_offset`).
    pub fn set_visible(&mut self, qh: &QueueHandle<Self>, on: bool) {
        if on == self.shown.is_some() {
            return;
        }
        if !on {
            self.shown = None; // dropping the LayerSurface destroys it
            return;
        }
        self.recompute_size();
        let surface = self.compositor.create_surface(qh);
        let layer = self.layer_shell.create_layer_surface(qh, surface, Layer::Overlay, Some("kyo-osk"), self.output.as_ref());
        layer.set_anchor(Anchor::BOTTOM | Anchor::LEFT | Anchor::RIGHT);
        layer.set_size(0, (self.kbd_height + self.headroom) as u32);
        layer.set_keyboard_interactivity(KeyboardInteractivity::None);
        self.apply_geometry(&layer);
        let viewport = self.viewporter.as_ref().map(|v| v.get_viewport(layer.wl_surface(), qh, NoEvents));
        let fractional = self.fractional_manager.as_ref().map(|m| m.get_fractional_scale(layer.wl_surface(), qh, ScaleData));
        layer.commit();
        self.shown = Some(Shown { layer, viewport, _fractional: fractional, width: 0, configured: false });
    }

    /// Re-applies the size after the screen rotated, the scale or the size setting changed.
    pub fn resize(&mut self) {
        self.recompute_size();
        if let Some(s) = &self.shown {
            s.layer.set_size(0, (self.kbd_height + self.headroom) as u32);
            self.apply_geometry(&s.layer);
            s.layer.commit();
        }
    }

    /// Draws `rgba` (premultiplied RGBA, physical px, whole surface incl. headroom).
    pub fn present(&mut self, rgba: &[u8], pw: u32, ph: u32) {
        let Some(s) = &self.shown else { return };
        if !s.configured {
            return;
        }
        let stride = pw as i32 * 4;
        let Ok((buffer, canvas)) = self.pool.create_buffer(pw as i32, ph as i32, stride, wl_shm::Format::Argb8888) else {
            log::error!("no shm buffer");
            return;
        };
        for (dst, src) in canvas.chunks_exact_mut(4).zip(rgba.chunks_exact(4)) {
            // RGBA (tiny-skia) -> BGRA little endian (Argb8888)
            dst[0] = src[2];
            dst[1] = src[1];
            dst[2] = src[0];
            dst[3] = src[3];
        }
        let surface = s.layer.wl_surface();
        if let Some(vp) = &s.viewport {
            vp.set_destination(s.width as i32, (self.kbd_height + self.headroom) as i32);
        }
        // touches only count on the keys, not in the headroom
        if let Ok(region) = Region::new(&self.compositor) {
            region.add(0, self.headroom as i32, s.width as i32, self.kbd_height as i32);
            surface.set_input_region(Some(region.wl_region()));
        }
        let _ = buffer.attach_to(surface);
        surface.damage_buffer(0, 0, pw as i32, ph as i32);
        surface.commit();
    }

    fn now(&self) -> u32 {
        self.clock.elapsed().as_millis() as u32
    }

    fn upload_keymap(&self) {
        let Some(vk) = &self.vk else { return };
        let text = format!("{}\0", self.keymap.text);
        let fd = match rustix::fs::memfd_create("kyo-osk-keymap", rustix::fs::MemfdFlags::CLOEXEC) {
            Ok(fd) => fd,
            Err(e) => return log::error!("memfd: {e}"),
        };
        let mut file = std::fs::File::from(fd);
        if let Err(e) = file.write_all(text.as_bytes()) {
            return log::error!("keymap write: {e}");
        }
        vk.keymap(1 /* XKB_V1 */, file.as_fd(), text.len() as u32);
    }
}

impl Sink for App {
    fn commit(&mut self, text: &str) {
        if let Some(im) = &self.im {
            im.commit_string(text.to_string());
            im.commit(self.im_serial);
        }
    }

    fn delete_before(&mut self, n: u32) {
        // input-method lengths are bytes: only possible when the app told us the text
        let range = self
            .surrounding
            .as_ref()
            .and_then(|(text, cursor, anchor)| kyo_osk::route::delete_range(text, *cursor, *anchor, n));
        match (range, &self.im) {
            (Some((before, after)), Some(im)) => {
                im.delete_surrounding_text(before, after);
                im.commit(self.im_serial);
            }
            _ => {
                if let Some(code) = self.keymap.code_for(kyo_osk::layout::Special::Backspace) {
                    for _ in 0..n {
                        self.key(code);
                    }
                }
            }
        }
    }

    fn key(&mut self, code: u32) {
        let t = self.now();
        // The compositor hands our keymap only to the window focused when it
        // arrives: send it again so the window focused now reads our codes.
        // Not while Ctrl is held, which a new keymap would reset.
        if self.vk_mods == 0 {
            self.upload_keymap();
        }
        if let Some(vk) = &self.vk {
            vk.key(t, code, 1);
            vk.key(t, code, 0);
        }
    }

    fn modifiers(&mut self, depressed: u32) {
        if depressed != 0 && self.vk_mods == 0 {
            self.upload_keymap();
        }
        self.vk_mods = depressed;
        if let Some(vk) = &self.vk {
            vk.modifiers(depressed, 0, 0, 0);
        }
    }
}

impl CompositorHandler for App {
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, factor: i32) {
        // only used when the compositor has no fractional scale
        if self.fractional_manager.is_none() {
            self.scale = factor as f64;
            self.queue.push_back(Input::Redraw);
        }
    }
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: u32) {}
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
}

impl OutputHandler for App {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.outputs
    }
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        self.track_output(output);
    }
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        self.track_output(output);
    }
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        if self.output.as_ref() == Some(&output) {
            self.output = None;
        }
    }
}

impl App {
    fn track_output(&mut self, output: wl_output::WlOutput) {
        let Some(info) = self.outputs.info(&output) else { return };
        if info.name.as_deref() != Some(OUTPUT) {
            return;
        }
        let Some((w, h)) = info.logical_size else { return };
        let size = (w as f32, h as f32);
        self.output = Some(output);
        if size != self.screen {
            self.screen = size;
            self.resize();
            self.queue.push_back(Input::Redraw);
        }
    }
}

impl SeatHandler for App {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
        self.use_seat(qh, seat);
    }
    fn new_capability(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat, cap: Capability) {
        // sctk does not call new_seat for the seat that exists at startup
        self.use_seat(qh, seat.clone());
        if cap == Capability::Touch && self.touch.is_none() {
            self.touch = self.seats.get_touch(qh, &seat).ok();
        }
    }
    fn remove_capability(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat, cap: Capability) {
        if cap == Capability::Touch {
            if let Some(t) = self.touch.take() {
                t.release();
            }
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl App {
    /// Creates the input method and the virtual keyboard on the first seat seen.
    fn use_seat(&mut self, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
        if self.seat.is_some() {
            return;
        }
        if let Some(m) = &self.im_manager {
            self.im = Some(m.get_input_method(&seat, qh, ImData));
        } else {
            log::warn!("no input-method-v2: only the fallback keyboard works");
        }
        if let Some(m) = &self.vk_manager {
            self.vk = Some(m.create_virtual_keyboard(&seat, qh, NoEvents));
            self.upload_keymap();
        } else {
            log::warn!("no virtual-keyboard-v1");
        }
        self.seat = Some(seat);
    }
}

impl TouchHandler for App {
    fn down(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_touch::WlTouch, _: u32, t: u32, surface: wl_surface::WlSurface, id: i32, pos: (f64, f64)) {
        let ours = self.shown.as_ref().is_some_and(|s| s.layer.wl_surface() == &surface);
        if ours {
            self.queue.push_back(Input::Down { id, x: pos.0 as f32, y: pos.1 as f32 - self.headroom, t });
        }
    }
    fn up(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_touch::WlTouch, _: u32, t: u32, id: i32) {
        self.queue.push_back(Input::Up { id, t });
    }
    fn motion(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_touch::WlTouch, t: u32, id: i32, pos: (f64, f64)) {
        self.queue.push_back(Input::Motion { id, x: pos.0 as f32, y: pos.1 as f32 - self.headroom, t });
    }
    fn shape(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_touch::WlTouch, _: i32, _: f64, _: f64) {}
    fn orientation(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_touch::WlTouch, _: i32, _: f64) {}
    fn cancel(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_touch::WlTouch) {
        self.queue.push_back(Input::Cancel);
    }
}

impl LayerShellHandler for App {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &LayerSurface) {
        self.shown = None;
    }
    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface, cfg: LayerSurfaceConfigure, _: u32) {
        if let Some(s) = self.shown.as_mut().filter(|s| &s.layer == layer) {
            s.width = cfg.new_size.0.max(1);
            s.configured = true;
            self.queue.push_back(Input::Redraw);
        }
    }
}

impl ShmHandler for App {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl ProvidesRegistryState for App {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

delegate_registry!(App);
smithay_client_toolkit::delegate_dispatch2!(App);

/// User data of objects whose events we ignore.
pub struct NoEvents;
/// User data of the input method.
pub struct ImData;
/// User data of the fractional scale object.
pub struct ScaleData;

impl<I: Proxy> Dispatch2<I, App> for NoEvents {
    fn event(&self, _: &mut App, _: &I, _: <I as Proxy>::Event, _: &Connection, _: &QueueHandle<App>) {}
}

impl Dispatch2<ZwpInputMethodV2, App> for ImData {
    fn event(&self, app: &mut App, _: &ZwpInputMethodV2, event: zwp_input_method_v2::Event, _: &Connection, _: &QueueHandle<App>) {
        use zwp_input_method_v2::Event;
        match event {
            Event::Activate => {
                app.im_pending = Some(true);
                app.pending_surrounding = None;
            }
            Event::Deactivate => app.im_pending = Some(false),
            Event::SurroundingText { text, cursor, anchor } => app.pending_surrounding = Some((text, cursor, anchor)),
            Event::Done => {
                app.im_serial = app.im_serial.wrapping_add(1);
                if let Some(on) = app.im_pending.take() {
                    if on != app.im_active {
                        app.im_active = on;
                        app.queue.push_back(if on { Input::Activate } else { Input::Deactivate });
                    }
                    if !on {
                        app.surrounding = None;
                    }
                }
                if app.im_active {
                    app.surrounding = app.pending_surrounding.take();
                }
            }
            Event::Unavailable => {
                log::warn!("input method unavailable (another one is running?)");
                app.im = None;
            }
            _ => {}
        }
    }
}

impl Dispatch2<WpFractionalScaleV1, App> for ScaleData {
    fn event(&self, app: &mut App, _: &WpFractionalScaleV1, event: wp_fractional_scale_v1::Event, _: &Connection, _: &QueueHandle<App>) {
        if let wp_fractional_scale_v1::Event::PreferredScale { scale } = event {
            app.scale = scale as f64 / 120.0;
            app.queue.push_back(Input::Redraw);
        }
    }
}
