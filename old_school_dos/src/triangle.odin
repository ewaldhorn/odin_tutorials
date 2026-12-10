package main

import "core:math"
import "core:math/rand"

// -------------------------------------------------------------------------------------- CONSTANTS
// Points drift at a random speed picked from this range, in pixels per second. The spread keeps the
// animation lively without any point crawling or tearing across the screen.
POINT_SPEED_MIN :: 120.0
POINT_SPEED_MAX :: 260.0

// ------------------------------------------------------------------------------------------------
// A single vertex of the shape: a position plus its own velocity. Because every point carries
// its own velocity, they move independently and the shape stretches and deforms as it travels.
// We basically just draw lines between each point, creating the illusion of a shape.
Point :: struct {
	x, y: f64,
	vx, vy: f64,
}

// ------------------------------------------------------------------------------------------------
// Create a point at a random position inside the canvas (w x h) with a random direction and speed.
// We pick a random angle around the full circle and turn it into a velocity vector with cos/sin,
// scaled by a random speed from our range.
init_point :: proc(w, h: f64) -> Point {
	angle := rand.float64_range(0, math.TAU)
	speed := rand.float64_range(POINT_SPEED_MIN, POINT_SPEED_MAX)
	return Point {
		x = rand.float64_range(0, w),
		y = rand.float64_range(0, h),
		vx = math.cos(angle) * speed,
		vy = math.sin(angle) * speed,
	}
}

// ------------------------------------------------------------------------------------------------
// Advance one axis of a point and bounce it off the edges. We take pointers to the position and
// velocity so this same code works for both x and y: lo/hi are the canvas bounds for that axis
// (0 to width, or 0 to height).
//
// If the point passes an edge we snap it back onto the edge and flip the velocity, which is what
// makes it bounce instead of sliding off screen.
//
// By taking pointers, we work on the actual values. Passing pointers is cheaper than copying the value,
// working with it and returning it and then replacing it in the array.
move_and_bounce :: proc(pos, vel: ^f64, dt, lo, hi: f64) {
	pos^ += vel^ * dt
	if pos^ < lo {
		pos^ = lo
		vel^ = -vel^
	} else if pos^ > hi {
		pos^ = hi
		vel^ = -vel^
	}
}

// ------------------------------------------------------------------------------------------------
// Update a point for one frame: move and bounce each axis independently, using the live canvas size
// as the bounds.
update_point :: proc(p: ^Point, w, h: f64, dt: f64) {
	move_and_bounce(&p.x, &p.vx, dt, 0, w)
	move_and_bounce(&p.y, &p.vy, dt, 0, h)
}

// ------------------------------------------------------------------------------------------------
// Draw the shape's outline by connecting each point to the next one. The modulo wraps the last
// point back around to the first, closing the loop (with two points it just draws the line twice,
// a small price to pay for convenience). Each line is just a call to the imported draw_line.
draw_polygon :: proc(points: []Point) {
	for i in 0..<len(points) {
		a := points[i]
		b := points[(i + 1) % len(points)]
		draw_line(a.x, a.y, b.x, b.y)
	}
}
