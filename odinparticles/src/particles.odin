package pixelrender

import "base:intrinsics"

// ─── Particle System ───
// Inspired by Frank Dvorak's Franks Laboratory "Pixelated Letters" effect
// Particles form text, scatter on mouse proximity, spring back to origin

MAX_PARTICLES :: 10000

// Tuning constants
MOUSE_RADIUS :: 100.0 // pixels — how close mouse needs to be to repel
MOUSE_RADIUS_SQ :: MOUSE_RADIUS * MOUSE_RADIUS
MOUSE_FORCE :: 15.0 // repulsion strength
EASE_FACTOR :: 0.05 // spring-back easing (0→1, lower = slower return)
FRICTION :: 0.95 // velocity damping per frame
PARTICLE_SIZE :: 2 // pixels per particle (drawn as filled square)

// Display text
DISPLAY_TEXT :: "OH HELLO THERE ODIN WASM"
FONT_SCALE :: 4 // each font pixel becomes 4×4 screen pixels

Particle :: struct {
	x:        f32, // current position
	y:        f32,
	origin_x: f32, // target (text) position
	origin_y: f32,
	vx:       f32, // velocity
	vy:       f32,
	r:        u8, // color
	g:        u8,
	b:        u8,
	active:   bool,
}

particles: [MAX_PARTICLES]Particle
active_particle_count: i32 = 0

// ─── Initialize particles from text ───
init_particles :: proc "contextless" () {
	// Get pixel positions for the display text
	text_bytes := [len(DISPLAY_TEXT)]u8 {
		'O',
		'H',
		' ',
		'H',
		'E',
		'L',
		'L',
		'O',
		' ',
		'T',
		'H',
		'E',
		'R',
		'E',
		' ',
		'O',
		'D',
		'I',
		'N',
		' ',
		'W',
		'A',
		'S',
		'M',
	}

	positions: [MAX_PARTICLES]TextPixelPos
	text_w := get_text_width(i32(len(DISPLAY_TEXT)), FONT_SCALE)
	text_h := get_text_height(FONT_SCALE)

	// Center text on screen
	offset_x := (SCREEN_W - text_w) / 2
	offset_y := (SCREEN_H - text_h) / 2

	pixel_count := get_text_pixels(
		&text_bytes[0],
		i32(len(DISPLAY_TEXT)),
		FONT_SCALE,
		offset_x,
		offset_y,
		&positions[0],
		MAX_PARTICLES,
	)

	active_particle_count = pixel_count

	// Initialize each particle
	for i in i32(0) ..< pixel_count {
		ox := f32(positions[i].x)
		oy := f32(positions[i].y)

		// Start scattered randomly across the screen
		start_x := rng_f32() * f32(SCREEN_W)
		start_y := rng_f32() * f32(SCREEN_H)

		// Color: cyberpunk gradient based on position
		t := f32(i) / f32(pixel_count)

		// Gradient from cyan (#00FFCC) through magenta (#FF00FF) to electric blue (#0088FF)
		cr: u8
		cg: u8
		cb: u8

		if t < 0.5 {
			s := t * 2.0
			cr = u8(f32(0) + s * f32(255))
			cg = u8(f32(255) - s * f32(255))
			cb = u8(f32(204) + s * f32(51))
		} else {
			s := (t - 0.5) * 2.0
			cr = u8(f32(255) - s * f32(255))
			cg = u8(f32(0) + s * f32(136))
			cb = u8(f32(255))
		}

		particles[i] = Particle {
			x        = start_x,
			y        = start_y,
			origin_x = ox,
			origin_y = oy,
			vx       = rng_f32_signed() * 50.0,
			vy       = rng_f32_signed() * 50.0,
			r        = cr,
			g        = cg,
			b        = cb,
			active   = true,
		}
	}
}

// ─── Update all particles ───
update_particles :: proc "contextless" (dt: f32, mx: f32, my: f32) {
	for i in i32(0) ..< active_particle_count {
		if !particles[i].active {
			continue
		}

		p := &particles[i]

		// Mouse repulsion
		dx := p.x - mx
		dy := p.y - my
		dist_sq := dx * dx + dy * dy

		if dist_sq < MOUSE_RADIUS_SQ && dist_sq > 0.1 {
			dist := intrinsics.sqrt(dist_sq)
			// Force inversely proportional to distance
			force := (MOUSE_RADIUS - dist) / MOUSE_RADIUS * MOUSE_FORCE
			nx := dx / dist
			ny := dy / dist
			p.vx += nx * force
			p.vy += ny * force
		}

		// Spring back to origin (easing)
		p.vx += (p.origin_x - p.x) * EASE_FACTOR
		p.vy += (p.origin_y - p.y) * EASE_FACTOR

		// Apply friction
		p.vx *= FRICTION
		p.vy *= FRICTION

		// Update position
		p.x += p.vx
		p.y += p.vy
	}
}

// ─── Render all particles into the framebuffer ───
render_particles :: proc "contextless" () {
	for i in i32(0) ..< active_particle_count {
		if !particles[i].active {
			continue
		}

		p := &particles[i]
		px := i32(p.x)
		py := i32(p.y)

		// Draw particle as a small filled square
		half: i32 = PARTICLE_SIZE / 2
		for dy in -half ..= half {
			for dx in -half ..= half {
				set_pixel(px + dx, py + dy, p.r, p.g, p.b, 255)
			}
		}
	}
}
