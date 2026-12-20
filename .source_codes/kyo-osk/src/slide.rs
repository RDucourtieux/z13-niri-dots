//! Where the layer surface sits while it slides, and what it reserves.

pub const SLIDE_MS: f32 = 160.0;

/// Bottom margin and exclusive zone for a surface `offset` px below its resting
/// place. Layer-shell counts the margin inside the exclusive zone, so the zone
/// grows with the offset: windows see a fixed band of `kbd` px for the whole
/// slide instead of a relayout per frame. Hiding reserves nothing.
pub fn layer_geometry(kbd: i32, offset: i32, reserving: bool) -> (i32, i32) {
    (-offset, if reserving { kbd + offset } else { 0 })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reserved_band_stays_fixed_while_sliding() {
        for offset in [0, 1, 100, 356, 484, 600] {
            let (margin, zone) = layer_geometry(356, offset, true);
            assert_eq!(margin, -offset);
            assert_eq!(zone + margin, 356, "offset {offset}");
            assert!(zone >= 0);
        }
    }

    #[test]
    fn hiding_reserves_nothing() {
        assert_eq!(layer_geometry(356, 200, false), (-200, 0));
    }
}
