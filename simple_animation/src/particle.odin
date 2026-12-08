package main

import "core:math/rand"

// ------------------------------------------------------------------------------------------------
PARTICLE_SPEED :: 60.0

// ------------------------------------------------------------------------------------------------
Particle :: struct {
	x, y: f64,
}

// ------------------------------------------------------------------------------------------------
// For a specified particle, up the position by the speed and delta time. This is safe to do, since
// we clamp delta time and it won't suddenly spike and cause jarringly large position changes.
//
// We also cater for particles that have left the screen (position is offscreen) by assigning them
// a fresh random X position and a Y position of 0, which is the top of the screen.
update_particle :: proc(p: ^Particle, dt: f64) {
	p.y += PARTICLE_SPEED * dt

	// Gone offscreen, give it a random X position and put it at the top of the screen.
	if p.y > CANVAS_HEIGHT {
		p.x = rand.float64_range(0, CANVAS_WIDTH)
		p.y = 0
	}
}

// ------------------------------------------------------------------------------------------------
// Use our draw_pixel function to draw a 3x3 rectangle for this particle.
draw_particle :: proc(p: Particle) {
	draw_pixel(p.x, p.y)
}
