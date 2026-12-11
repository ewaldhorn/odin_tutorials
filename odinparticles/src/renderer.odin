package pixelrender

// ─── Clear entire framebuffer ───
clear_screen :: proc "contextless" (r: u8, g: u8, b: u8) {
	for i in 0 ..< PIXEL_COUNT {
		offset := i * 4
		framebuffer[offset + 0] = r
		framebuffer[offset + 1] = g
		framebuffer[offset + 2] = b
		framebuffer[offset + 3] = 255
	}
}

// ─── Set a single pixel (bounds-checked) ───
set_pixel :: proc "contextless" (x: i32, y: i32, r: u8, g: u8, b: u8, a: u8) {
	if x < 0 || x >= SCREEN_W || y < 0 || y >= SCREEN_H {
		return
	}
	offset := (y * SCREEN_W + x) * 4
	framebuffer[offset + 0] = r
	framebuffer[offset + 1] = g
	framebuffer[offset + 2] = b
	framebuffer[offset + 3] = a
}
