package main

// -------------------------------------------------------------------------------------- CONSTANTS
// The +/- buttons in the page let you change how many points the shape is drawn with. Any count
// from 2 (a line) up to 50 works; JavaScript clamps the buttons to this range and we clamp again
// here as a safety net. Each point moves independently, so the shape stretches and deforms as it
// travels instead of moving around as one rigid body. If you've ever seen old DOS screensavers,
// this should look pretty familiar.
MIN_POINTS :: 2
MAX_POINTS :: 50

// Delta time clamped value. I'll explain more where it's actually used.
MAX_DT :: 0.05

// ---------------------------------------------------------------------------------------- GLOBALS
// Storage for every point the shape can ever have, plus how many of them are currently alive.
// Points are created on demand when the count from JavaScript grows, so nothing is allocated per
// frame. Each Point carries its own position and velocity, which is what lets the shape deform as
// it bounces around the canvas. While it may look like we are adding or removing points, we are,
// in fact, doing no such thing. This is how many games and high-performance apps work, they eliminate
// the memory allocation/deallocation churn by reusing a fixed pool of memory.
points: [MAX_POINTS]Point
active_point_count: int

// ------------------------------------------------------------------------------------------------
// odin.js calls this exported procedure on every requestAnimationFrame, passing in the delta time
// since the last call. We keep the default "odin" calling convention here (unlike our foreign
// imports) because it gives us a handy context.temp_allocator for any memory allocation we might
// need to do during the frame.
@(export)
step :: proc(dt: f64) -> (keep_going: bool) {
	// Clamp delta time to prevent sudden jumps after tab switches or frame stalls. A common
	// pitfall is forgetting this, and then any calcs you do with delta time are at risk of
	// becoming obscenely large and visually that can be really jarring.
	clamped_dt := min(dt, MAX_DT)

	// Query the canvas size from JavaScript every frame. The canvas re-fits itself on window
	// resize, so we never hardcode dimensions and points always bounce off the real edges.
	w := canvas_width()
	h := canvas_height()

	// The +/- buttons live in the page's JavaScript. Ask it how many points we should have right
	// now and clamp to our bounds, then grow by creating fresh random points for any new slots.
	// Shrinking just lowers the count, so the tail of the array stops being updated or drawn.
	want := min(max(int(point_count()), MIN_POINTS), MAX_POINTS)
	for i in active_point_count..<want {
		points[i] = init_point(w, h)
	}
	active_point_count = want

	// clear the screen each frame (paints the dark green background)
	clear_screen()

	// move every point, bouncing it off an edge if it reaches one
	for &p in points[:active_point_count] {
		update_point(&p, w, h, clamped_dt)
	}

	// now draw everything: connect the points with light green lines
	// we draw it as a polygon because, well, that's actually what it is!
	draw_polygon(points[:active_point_count])

	// free any memory we reserved for this frame, if at all
	free_all(context.temp_allocator)

	// signal all ok, let's keep going
	return true
}

// ------------------------------------------------------------------------------------------------
// The main procedure for our app. Odin handily calls this on our behalf at startup. We ask the page
// how many points it starts us with and create them with random positions and velocities inside the
// current canvas size. step keeps the count in sync from then on.
main :: proc() {
	w := canvas_width()
	h := canvas_height()
	active_point_count = min(max(int(point_count()), MIN_POINTS), MAX_POINTS)
	for i in 0..<active_point_count {
		points[i] = init_point(w, h)
	}
}
