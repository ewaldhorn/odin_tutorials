// Inclusive TCP port range representation, parsing, and zero allocation formatting.
//
// Because every procedure in this file operates on plain value structs, stack buffers, and enum
// error codes, it requires zero heap allocations and needs no cleanup.
package main

import "core:fmt"
import "core:strconv"
import "core:strings"

// ================================================================================================
// Constants and Types

MIN_PORT :: 1
MAX_PORT :: 65535

// Port_Range represents an inclusive TCP port interval [start, end].
Port_Range :: struct {
	start: int,
	end:   int,
}

// Port_Range_Error classifies parse and bounds failures without heap allocating error strings.
Port_Range_Error :: enum {
	None,
	Invalid_Start,
	Invalid_End,
	Out_Of_Bounds,
}

// ================================================================================================
// Port Range Helpers

// port_range_len returns the number of ports in the range, or 0 if end < start.
port_range_len :: proc(r: Port_Range) -> int {
	if r.end < r.start {
		return 0
	}
	return r.end - r.start + 1
}

// port_range_format writes a single port as "N" or a multiport range as "start-end" into buf.
// Formatting into a caller supplied stack slice via fmt.bprintf avoids heap allocation completely.
port_range_format :: proc(r: Port_Range, buf: []u8) -> string {
	if r.start == r.end {
		return fmt.bprintf(buf, "%d", r.start)
	}
	return fmt.bprintf(buf, "%d-%d", r.start, r.end)
}

// parse_decimal_port validates that s is non empty and consists purely of ASCII digits before
// calling strconv.parse_int(). Checking digits up front rejects signs ("-80"), whitespace, and
// extra separators ("1-2-3") consistently.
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

// parse_port_range parses a single port (such as "80") or an inclusive range (such as "1-1024").
// Both endpoints must fall within MIN_PORT..=MAX_PORT with start <= end.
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
