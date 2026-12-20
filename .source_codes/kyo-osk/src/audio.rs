//! Plays the key click (kyo_osk::sound) on the default output.
//!
//! The stream is open only while the keyboard is on screen, so the sound card
//! is not kept awake for nothing; a press only sets a flag the audio thread reads.

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{BufferSize, FromSample, SampleFormat, SizedSample, StreamConfig};
use kyo_osk::sound::Voice;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

/// Frames per buffer asked for: about 10 ms at 48 kHz, so the click follows the finger.
const FRAMES: u32 = 512;

pub struct Clicker {
    pressed: Arc<AtomicBool>,
    stream: Option<cpal::Stream>,
}

impl Clicker {
    pub fn new() -> Clicker {
        Clicker { pressed: Arc::new(AtomicBool::new(false)), stream: None }
    }

    /// Opens the output stream if it is not open yet. Failures are logged: no click.
    pub fn open(&mut self) {
        if self.stream.is_some() {
            return;
        }
        match self.build() {
            Ok(s) => self.stream = Some(s),
            Err(e) => log::warn!("key click: {e}"),
        }
    }

    pub fn close(&mut self) {
        self.stream = None;
    }

    pub fn click(&self) {
        if self.stream.is_some() {
            self.pressed.store(true, Ordering::Relaxed);
        }
    }

    fn build(&self) -> anyhow::Result<cpal::Stream> {
        let device = cpal::default_host().default_output_device().ok_or_else(|| anyhow::anyhow!("no output device"))?;
        let supported = device.default_output_config()?;
        let format = supported.sample_format();
        let base: StreamConfig = supported.into();
        // a small buffer first, the device's own if it refuses
        let small = StreamConfig { buffer_size: BufferSize::Fixed(FRAMES), ..base.clone() };
        let stream = self.build_as(&device, format, small).or_else(|e| {
            log::debug!("key click: {FRAMES}-frame buffer refused ({e}), using the default");
            self.build_as(&device, format, base)
        })?;
        stream.play()?;
        Ok(stream)
    }

    fn build_as(&self, device: &cpal::Device, format: SampleFormat, config: StreamConfig) -> anyhow::Result<cpal::Stream> {
        match format {
            SampleFormat::F32 => self.build_typed::<f32>(device, config),
            SampleFormat::I16 => self.build_typed::<i16>(device, config),
            SampleFormat::I32 => self.build_typed::<i32>(device, config),
            SampleFormat::U16 => self.build_typed::<u16>(device, config),
            f => Err(anyhow::anyhow!("sample format {f} not handled")),
        }
    }

    fn build_typed<T: SizedSample + FromSample<f32>>(&self, device: &cpal::Device, config: StreamConfig) -> anyhow::Result<cpal::Stream> {
        let channels = config.channels as usize;
        let mut voice = Voice::new(config.sample_rate);
        let mut buf: Vec<f32> = Vec::new();
        let pressed = self.pressed.clone();
        let stream = device.build_output_stream(
            config,
            move |out: &mut [T], _: &cpal::OutputCallbackInfo| {
                buf.resize(out.len(), 0.0);
                voice.fill(&mut buf, channels, pressed.swap(false, Ordering::Relaxed));
                for (o, s) in out.iter_mut().zip(&buf) {
                    *o = T::from_sample(*s);
                }
            },
            |e| log::warn!("key click stream: {e}"),
            None,
        )?;
        Ok(stream)
    }
}
