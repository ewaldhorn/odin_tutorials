package main

// ------------------------------------------------------------------------------------------------
// We created an import for "canvas" which we define in the JavaScript inside index.html. We call
// it html_canvas here, just to make the distinction clear between this Odin import and the canvas
// element itself.
foreign import html_canvas "canvas"

// ------------------------------------------------------------------------------------------------
// Calling these procedures contextless means the Odin default context property is not passed, which
// is important since the JavaScript functions this maps to do not expect an Odin context object.
//
// We don't give these procedure definitions bodies, since they are actually provided by the
// environment and we simply call them with the correct parameters. clear_screen paints the dark
// green background over the whole canvas, draw_line strokes a light green line between two points,
// and canvas_width / canvas_height report the live canvas size in CSS pixels (not the
// devicePixelRatio-scaled backing store) so Odin can re-fit on window resize instead of hardcoding
// dimensions and point speeds stay consistent on any screen, and point_count reports how many
// points the page's +/- buttons currently ask for.
@(default_calling_convention = "contextless")
foreign html_canvas {
	clear_screen :: proc() ---
	draw_line :: proc(x1, y1, x2, y2: f64) ---
	canvas_width :: proc() -> f64 ---
	canvas_height :: proc() -> f64 ---
	point_count :: proc() -> i32 ---
}

// ------------------------------------------------------------------------------------------------
// From here on out we simply call clear_screen or draw_line like normal Odin procedures, since they
// are now imported and bound. Pretty easy, right? And so powerful too. We can basically give Odin
// whatever JavaScript superpowers we need using this technique.