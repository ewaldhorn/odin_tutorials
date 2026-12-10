package main

import "core:math/rand"
import "core:sys/wasm/js"

// -------------------------------------------------------------------------------------- CONSTANTS
CANVAS_WIDTH :: 800.0
HALF_CANVAS_WIDTH :: CANVAS_WIDTH / 2
CANVAS_HEIGHT :: 600.0
PARTICLE_COUNT :: 50

// ------------------------------------------------------------------------------------------------
// We create an enum for the input values we care about. In this example, it's just left and right.
// This then feeds into the bit_set called "keys". Bit sets are pretty useful, especially for this
// kind of thing where we want to keep track of which keys are active.
Input :: enum {
	Left,
	Right,
}

// ---------------------------------------------------------------------------------------- GLOBALS
keys: bit_set[Input]
player: Player
particles: [PARTICLE_COUNT]Particle

// ------------------------------------------------------------------------------------------------
// Because "keys" is a bit set, we can use +/- to set or remove active keys from the set. On key down,
// we add Left to keys, for example, when the left arrow key is active.
on_key_down :: proc(e: js.Event) {
	switch e.key.key {
	case "ArrowLeft":
		keys += {.Left}
	case "ArrowRight":
		keys += {.Right}
	}
}

// ------------------------------------------------------------------------------------------------
// Pretty much like on_key_down, except here we just remove the pressed key instead of adding it.
on_key_up :: proc(e: js.Event) {
	switch e.key.key {
	case "ArrowLeft":
		keys -= {.Left}
	case "ArrowRight":
		keys -= {.Right}
	}
}

// ------------------------------------------------------------------------------------------------
// Keep the default "odin" calling convention because odin.js passes odin_ctx as the final argument.
// This is different to the foreign procedures we declared, and can be a trap. We want the default
// calling convention here, as it gives us a handy context.temp_allocator for any memory allocation
// we might need to do.
//
// The step procedure is a convention used by Odin. In odin.js, you will find a runWasm function
// which calls the automatically exported _start and _end procedures, but it also, if there's one,
// calls the step procedure. So by defining one, and exporting it so it's visible to the JavaScript
// context, Odin helps us by calling this step procedure on every requestAnimationFrame call. Handily,
// it also passes in the delta time since the last call.
//
// That's why we clamp delta time, who knows how long the browser has had since the last requestAnimationFrame,
// we could have lost focus for quite a while and suddenly get focus again.
@(export)
step :: proc(dt: f64) -> (keep_going: bool) {
	// Clamp delta time to prevent sudden jumps after tab switches or frame stalls.
	// A common pitfall is forgetting this, and then any calcs you do with delta time is at risk.
	clamped_dt := min(dt, 0.05)

	// clear the screen each frame
	clear_screen()

	// update the player and particle positions.
	update_player(&player, clamped_dt)
	for &p in particles {
		update_particle(&p, clamped_dt)
	}

	// now draw everything
	draw_player(player)
	for p in particles {
		draw_particle(p)
	}

	// free any memory we reserved for this frame
	free_all(context.temp_allocator)

	// signal all ok, keep going
	return true
}

// ------------------------------------------------------------------------------------------------
// The main procedure for our app.
//
// We set up the player.
// Create the particles.
// Set the event listeners.
//
// Odin handily calls this on our behalf.
main :: proc() {
	// Place the player in the middle of the screen.
	player = Player {
		x = HALF_CANVAS_WIDTH - HALF_PLAYER_WIDTH,
	}

	// Create the particles, assign them random positions at the start.
	for &p in particles {
		p = Particle {
			x = rand.float64_range(0, CANVAS_WIDTH),
			y = rand.float64_range(0, 500),
		}
	}

	// Register event listeners. We care about Key_Down and Key_Up only
	js.add_document_event_listener(.Key_Down, nil, on_key_down)
	js.add_document_event_listener(.Key_Up, nil, on_key_up)
}
