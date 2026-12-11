pub const Coordinate = struct {
    radius: f32,

    pub fn init(x_coord: f32, y_coord: f32) Coordinate {
        return Coordinate{ .radius = (x_coord * x_coord) + (y_coord * y_coord) };
    }

    pub fn score(self: Coordinate) usize {
        return if (self.radius > 100) 0 else if (self.radius > 25) 1 else if (self.radius > 1) 5 else 10;
    }
};