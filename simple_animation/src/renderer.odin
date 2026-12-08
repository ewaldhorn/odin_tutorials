package main

// ------------------------------------------------------------------------------------------------
// We created an import for "canvas" which we define in the JavaScript inside index.html We call
// it html_canvas here, just to make the distinction clear. The we set up a contextless list of calls,
// one procedure each, for the ones we are interested in.
foreign import html_canvas "canvas"

// ------------------------------------------------------------------------------------------------
// Calling these procedures contextless means the Odin default context property is not passed, which
// is important since the JavaScript functions this maps to do not expect an Odin context object.
//
// We don't give these procedure definitions bodies, since they are actually provided by the environment
// and we simply call them with the correct parameters.
@(default_calling_convention = "contextless")
foreign html_canvas {
	clear_screen :: proc() ---
	fill_rect    :: proc(x, y, w, h: f64) ---
}

// ================================================================================================
// From here, we simply call clear_screen or fill_rect like normal Odin procedures, since they are
// now imported and bound. Pretty easy, right? And so powerful too. We can basically give Odin whatever
// JavaScript superpowers we need using this technique.

// ------------------------------------------------------------------------------------------------
// We simply call fill_rect to draw our desired rectangle. We could also call it directly, I just
// wanted to show how easy it is.
draw_rect :: proc(x, y, w, h: f64) {
	fill_rect(x, y, w, h)
}

// ------------------------------------------------------------------------------------------------
// Draw a 3x3 pixel square so particles remain clearly visible on the canvas. We do this by calling
// fill_rect again, but by supplying a static width and height.
draw_pixel :: proc(x, y: f64) {
	fill_rect(x, y, 3, 3)
}
