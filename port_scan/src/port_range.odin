// Everything about TCP port ranges lives here: what a range looks like as a value, how we parse one
// from text like "1-1024", and how we format one back out again without touching the heap. Every
// procedure works on plain value structs, stack buffers, and enum error codes, so there is nothing
// to allocate and nothing to clean up. It is also the smallest module in the project, which makes
// it a friendly place to start reading if you are new to the codebase.
package main

import "core:fmt"
import "core:strconv"
import "core:strings"

// ================================================================================================
// Constants and Types

// Ports live in a 16 bit space, so the valid numbers run from 0 to 65535. We start at 1 because
// port 0 is reserved (it means "this packet goes nowhere" in some APIs), and 65535 is simply the
// biggest value that fits. These two constants are the only source of truth for bounds checking.
MIN_PORT :: 1
MAX_PORT :: 65535

// ------------------------------------------------------------------------------------------------
// An inclusive interval [start, end]. Inclusive on both ends means "1-1024" really does contain
// port 1 and port 1024, which is why the length math below adds one at the end. Two ints are all a
// range needs; there is no reason to get fancier than that.
Port_Range :: struct {
	start: int,
	end:   int,
}

// ------------------------------------------------------------------------------------------------
// Why an enum instead of a string error? Because building error strings means allocating, and this
// file promised zero allocations. The enum also lets callers switch on the exact failure mode
// instead of matching against text, which is both faster and harder to get wrong.
Port_Range_Error :: enum {
	None,
	Invalid_Start,
	Invalid_End,
	Out_Of_Bounds,
}

// ================================================================================================
// Port Range Helpers

// Count how many ports are in the range. Both ends count, hence the +1: "80-80" is one port, not
// zero. If someone hands us a reversed range (end before start) we return 0 instead of nonsense,
// and callers that care will have already rejected it during parsing.
port_range_len :: proc(r: Port_Range) -> int {
	if r.end < r.start {
		return 0
	}
	return r.end - r.start + 1
}

// ------------------------------------------------------------------------------------------------
// Turn a range back into the text form we parse: "80" for a single port, "1-1024" for a real one.
// The caller hands us a stack buffer and fmt.bprintf writes straight into it, so formatting costs
// nothing on the heap. This is what lets the scanner echo ranges in its output without any
// allocation drama.
port_range_format :: proc(r: Port_Range, buf: []u8) -> string {
	if r.start == r.end {
		return fmt.bprintf(buf, "%d", r.start)
	}
	return fmt.bprintf(buf, "%d-%d", r.start, r.end)
}

// ------------------------------------------------------------------------------------------------
// Parse a string that must be nothing but ASCII digits. We check every character by hand before
// handing off to strconv.parse_int, which rejects signs ("-80"), whitespace, and stray extra
// separators ("1-2-3") in one consistent sweep. A common pitfall is trusting the parser to catch
// junk for you; it does not, so we roll our own gate first. The private attribute keeps this
// helper from leaking into the rest of the package.
@(private="file")
parse_decimal_port :: proc(s: string) -> (val: int, ok: bool) {
	if len(s) == 0 {
		return 0, false
	}
	for i in 0 ..< len(s) {
		if s[i] < '0' || s[i] > '9' {
			return 0, false
		}
	}
	return strconv.parse_int(s, 10)
}

// ------------------------------------------------------------------------------------------------
// Parse what the user typed on the command line: either a single port ("80") or an inclusive range
// ("1-1024"). We split on the first dash only, run both halves through the digits-only gate above,
// then bounds check everything in one place at the bottom. Reversed ranges and out of bounds ports
// are rejected here so the rest of the program never has to think about them again.
parse_port_range :: proc(spec: string) -> (r: Port_Range, err: Port_Range_Error) {
	dash_idx := strings.index_byte(spec, '-')
	start: int
	end: int
	ok: bool

	if dash_idx == -1 {
		start, ok = parse_decimal_port(spec)
		if !ok {
			return {}, .Invalid_Start
		}
		end = start
	} else {
		start_str := spec[:dash_idx]
		end_str := spec[dash_idx + 1:]

		start, ok = parse_decimal_port(start_str)
		if !ok {
			return {}, .Invalid_Start
		}

		end, ok = parse_decimal_port(end_str)
		if !ok {
			return {}, .Invalid_End
		}
	}

	if start < MIN_PORT || end > MAX_PORT || start > end {
		return {}, .Out_Of_Bounds
	}

	return Port_Range{start = start, end = end}, .None
}
