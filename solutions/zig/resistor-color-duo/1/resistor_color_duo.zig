pub const ColorBand = enum(usize) {
    black,
    brown,
    red,
    orange,
    yellow,
    green,
    blue,
    violet,
    grey,
    white,
};

pub fn colorCode(colors: [2]ColorBand) usize {
    const first_colour: usize = @intFromEnum(colors[0]) * 10;
    const second_colour: usize = @intFromEnum(colors[1]);
    return first_colour + second_colour;
}