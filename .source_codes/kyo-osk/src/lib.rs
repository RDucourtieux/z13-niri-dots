//! kyo-osk: a touch keyboard for niri on the ASUS ROG Flow Z13.
//! Pure logic lives here (tested); `main.rs` and `wl.rs` wire it to Wayland.
pub mod layout;
pub mod gesture;
pub mod visibility;
pub mod keymap;
pub mod route;
pub mod theme;
pub mod render;
pub mod ipc;
pub mod settings;
pub mod sound;
pub mod slide;
