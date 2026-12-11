// This stub file contains items which aren't used yet; feel free to remove this module attribute
// to enable stricter warnings.
#![allow(unused)]

pub fn production_rate_per_hour(speed: u8) -> f64 {
    let rate_per_hour = 221.0;
    let raw_total = speed as f64 * rate_per_hour;
    if speed >= 9 {
        return raw_total * 0.77;
    } else if speed >= 5 {
        return raw_total * 0.9;
    } else {
        return raw_total * 1.0;
    }
}

pub fn working_items_per_minute(speed: u8) -> u32 {
    (production_rate_per_hour(speed) / 60.0) as u32
}
