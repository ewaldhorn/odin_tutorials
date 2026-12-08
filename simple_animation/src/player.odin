package main

// ------------------------------------------------------------------------------------------------
PLAYER_SPEED :: 200.0
PLAYER_MIN_X :: 0.0
PLAYER_MAX_X :: 770.0
PLAYER_Y :: 540.0
PLAYER_WIDTH :: 30.0
HALF_PLAYER_WDITH :: PLAYER_WIDTH / 2
PLAYER_HEIGHT :: 60.0

// ------------------------------------------------------------------------------------------------
Player :: struct {
	x: f64,
}

// ------------------------------------------------------------------------------------------------
// Update the player position, if there's any movement of course. If there's no movement, the x delta (dx),
// remains 0.0 so nothing happens.
//
// Tempting to use a switch, but then you could get into a scenario where both keys are active, and
// instead of cancelling one another out, the first switch option would always trigger... Not ideal.
update_player :: proc(p: ^Player, dt: f64) {
	dx: f64

	if .Left in keys {
		dx -= PLAYER_SPEED * dt
	}

	if .Right in keys {
		dx += PLAYER_SPEED * dt
	}

	p.x = clamp(p.x + dx, PLAYER_MIN_X, PLAYER_MAX_X)
}

// ------------------------------------------------------------------------------------------------
// We just draw a simple rectangle to indicate the player's position.
draw_player :: proc(p: Player) {
	draw_rect(p.x, PLAYER_Y, PLAYER_WIDTH, PLAYER_HEIGHT)
}
