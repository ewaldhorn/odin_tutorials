pub const Planet = enum {
    earth,
    mercury,
    venus,
    mars,
    jupiter,
    saturn,
    uranus,
    neptune,

    const earthYearInSeconds: f64 = 31557600.0;

    pub fn age(self: Planet, seconds: usize) f64 {
        switch (self) {
            .earth => return @as(f64, @floatFromInt(seconds)) / earthYearInSeconds,
            .mercury => return @as(f64, @floatFromInt(seconds)) / (earthYearInSeconds * 0.2408467),
            .venus => return @as(f64, @floatFromInt(seconds)) / (earthYearInSeconds * 0.61519726),
            .mars => return @as(f64, @floatFromInt(seconds)) / (earthYearInSeconds * 1.8808158),
            .jupiter => return @as(f64, @floatFromInt(seconds)) / (earthYearInSeconds * 11.862615),
            .saturn => return @as(f64, @floatFromInt(seconds)) / (earthYearInSeconds * 29.447498),
            .uranus => return @as(f64, @floatFromInt(seconds)) / (earthYearInSeconds * 84.016846),
            .neptune => return @as(f64, @floatFromInt(seconds)) / (earthYearInSeconds * 164.79132),
        }

        return seconds;
    }
};