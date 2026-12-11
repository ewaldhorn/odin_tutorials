// NOTE: All internal procedures are marked "proc \"contextless\"" to avoid runtime context usage.
package pixelrender

// ─── Screen Constants ───
SCREEN_W :: 800
SCREEN_H :: 600
PIXEL_COUNT :: SCREEN_W * SCREEN_H
BUFFER_SIZE :: PIXEL_COUNT * 4 // RGBA

// ─── Framebuffer ───
framebuffer: [BUFFER_SIZE]u8

// ─── Mouse state ───
mouse_x: f32 = -1000
mouse_y: f32 = -1000

// ─── Time tracking ───
total_time: f32 = 0

// ─── Exported: return pointer to framebuffer ───
@(export)
get_framebuffer_ptr :: proc "c" () -> rawptr {
	return &framebuffer
}

// ─── Exported: screen dimensions ───
@(export)
get_screen_width :: proc "c" () -> i32 {
	return SCREEN_W
}

@(export)
get_screen_height :: proc "c" () -> i32 {
	return SCREEN_H
}

// ─── Odin entry point ───
main :: proc() {}

// ─── Exported: initialization ───
@(export)
init :: proc "c" () {
	init_particles()
}

// ─── Exported: main update/render loop ───
@(export)
step :: proc "c" (dt: f32) -> bool {
	total_time += dt

	// Clear to dark background
	clear_screen(5, 5, 20)

	// Update and render particles
	update_particles(dt, mouse_x, mouse_y)
	render_particles()

	return true
}

// ─── Exported: mouse position update ───
@(export)
on_mouse_move :: proc "c" (x: f32, y: f32) {
	mouse_x = x
	mouse_y = y
}

// ─── Exported: mouse leave ───
@(export)
on_mouse_leave :: proc "c" () {
	mouse_x = -1000
	mouse_y = -1000
}

// ─── Exported: set random seed ───
@(export)
set_random_seed :: proc "c" (seed: u32) {
	rng_state = seed
	if rng_state == 0 {
		rng_state = 12345
	}
}

// ─── Simple xorshift RNG (no imports needed) ───
rng_state: u32 = 12345

rng_next :: proc "contextless" () -> u32 {
	rng_state ~= rng_state << 13
	rng_state ~= rng_state >> 17
	rng_state ~= rng_state << 5
	return rng_state
}

// Random f32 in [0, 1)
rng_f32 :: proc "contextless" () -> f32 {
	return f32(rng_next() & 0x7FFFFF) / f32(0x800000)
}

// Random f32 in [-1, 1)
rng_f32_signed :: proc "contextless" () -> f32 {
	return rng_f32() * 2.0 - 1.0
}

// Random f32 in [min, max)
rng_range :: proc "contextless" (min_val: f32, max_val: f32) -> f32 {
	return min_val + rng_f32() * (max_val - min_val)
}
