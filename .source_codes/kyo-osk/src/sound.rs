//! The key click: a short, quiet tick played on every key press.

/// Length of the click.
const MS: f32 = 25.0;
/// Peak level (full scale = 1): discreet.
const PEAK: f32 = 0.18;

/// The click at `rate` Hz, mono: a soft 1.6 kHz tick with a little noise for
/// the "key" in it, a 1 ms fade-in and a fast decay, so it starts and ends
/// without a pop.
pub fn click(rate: u32) -> Vec<f32> {
    let n = (rate as f32 * MS / 1000.0) as usize;
    let mut seed: u32 = 0x9e37_79b9;
    let mut noise = move || {
        // xorshift: the same click every time
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        seed as f32 / u32::MAX as f32 * 2.0 - 1.0
    };
    let mut out: Vec<f32> = (0..n)
        .map(|i| {
            let t = i as f32 / rate as f32;
            let fade_in = (t / 0.001).min(1.0);
            let tone = (std::f32::consts::TAU * 1600.0 * t).sin() * (-t / 0.003).exp();
            let hiss = noise() * 0.6 * (-t / 0.0015).exp();
            fade_in * (tone + hiss)
        })
        .collect();
    let peak = out.iter().fold(0.0f32, |m, s| m.max(s.abs()));
    if peak > 0.0 {
        out.iter_mut().for_each(|s| *s *= PEAK / peak);
    }
    out
}

/// Plays the click into an audio buffer; a new press restarts it.
pub struct Voice {
    click: Vec<f32>,
    pos: Option<usize>,
}

impl Voice {
    pub fn new(rate: u32) -> Voice {
        Voice { click: click(rate), pos: None }
    }

    /// Fills `out` (interleaved, `channels` per frame); `pressed`: a key was
    /// pressed since the last call.
    pub fn fill(&mut self, out: &mut [f32], channels: usize, pressed: bool) {
        if pressed {
            self.pos = Some(0);
        }
        for frame in out.chunks_mut(channels.max(1)) {
            let s = match self.pos {
                Some(p) if p < self.click.len() => {
                    self.pos = Some(p + 1);
                    self.click[p]
                }
                _ => {
                    self.pos = None;
                    0.0
                }
            };
            frame.fill(s);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: u32 = 48_000;

    #[test]
    fn click_is_short_and_quiet() {
        let c = click(RATE);
        let ms = c.len() as f32 * 1000.0 / RATE as f32;
        assert!((15.0..=40.0).contains(&ms), "{ms} ms");
        let peak = c.iter().fold(0.0f32, |m, s| m.max(s.abs()));
        assert!((0.05..=0.25).contains(&peak), "peak {peak}");
        assert!(c[0].abs() < 0.01, "starts without a pop");
        let tail = &c[c.len() * 9 / 10..];
        assert!(tail.iter().all(|s| s.abs() < 0.01), "ends without a pop");
    }

    #[test]
    fn silent_without_a_press() {
        let mut v = Voice::new(RATE);
        let mut out = vec![1.0; 256];
        v.fill(&mut out, 2, false);
        assert!(out.iter().all(|s| *s == 0.0));
    }

    #[test]
    fn a_press_plays_the_click_on_every_channel() {
        let mut v = Voice::new(RATE);
        let c = click(RATE);
        let mut out = vec![0.0; 200];
        v.fill(&mut out, 2, true);
        for i in 0..100 {
            assert_eq!((out[2 * i], out[2 * i + 1]), (c[i], c[i]));
        }
    }

    #[test]
    fn the_click_runs_on_into_the_next_buffer_then_stops() {
        let mut v = Voice::new(RATE);
        let c = click(RATE);
        let mut a = vec![0.0; 100];
        v.fill(&mut a, 1, true);
        let mut b = vec![0.0; c.len()];
        v.fill(&mut b, 1, false);
        assert_eq!(b[0], c[100]);
        assert_eq!(b[c.len() - 101], c[c.len() - 1]);
        assert!(b[c.len() - 100..].iter().all(|s| *s == 0.0));
    }

    #[test]
    fn a_new_press_restarts_the_click() {
        let mut v = Voice::new(RATE);
        let c = click(RATE);
        let mut out = vec![0.0; 100];
        v.fill(&mut out, 1, true);
        v.fill(&mut out, 1, true);
        assert_eq!(out[..10], c[..10]);
    }
}
