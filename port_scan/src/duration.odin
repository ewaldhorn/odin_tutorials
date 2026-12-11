// Odin's core:time.Duration is an i64 counting nanoseconds, but core:time does not ship
// a parser for compound syntax like "1m30s" or "500ms". So we roll our own here, with overflow safe
// i128 intermediate math so that absurd inputs cannot wrap around into something plausible.
package main

import "core:time"

// ================================================================================================
// Duration Parsing

// None means just that
// Empty means "" was passed
// Invalid_Format means the string is invalid
// Unknown_Unit means we do not recognize the suffix
// Overflow means the number is too big to fit in an i64
Duration_Error :: enum {
	None,
	Empty,
	Invalid_Format,
	Unknown_Unit,
	Overflow,
}

// ------------------------------------------------------------------------------------------------
// Keep track of how many nanoseconds each unit type is worth ("ms", "h", ...)
@(private="file")
Unit_Entry :: struct {
	suffix: string,
	nanos:  i128,
}

// ------------------------------------------------------------------------------------------------
// All the units we accept.
// We keep track of how many nanoseconds each is worth to make calcs simpler.
@(private="file")
UNIT_TABLE := [?]Unit_Entry{
	{"ns", 1},
	{"us", 1_000},
	{"µs", 1_000}, // different unicode characters actually
	{"μs", 1_000}, // different unicode characters actually
	{"ms", 1_000_000},
	{"s",  1_000_000_000},
	{"m",  60 * 1_000_000_000},
	{"h",  3600 * 1_000_000_000},
}

// ------------------------------------------------------------------------------------------------
// Find the unit and get how many nano seconds it's worth. There's only 8, so a simple for loop
// is more than good enough.
@(private) // package private
lookup_unit_nanos :: proc(unit: string) -> (nanos: i128, ok: bool) {
	for entry in UNIT_TABLE {
		if entry.suffix == unit {
			return entry.nanos, true
		}
	}
	return 0, false
}

// ------------------------------------------------------------------------------------------------
// Parse a time duration string such as "500ms", "1.5s", or "1m30s".
// The grammar is: `[+|-](0 | (<int>[.<frac>]<unit>)+)`:
// 	- an optional sign
// 	- one or more number-plus-unit segments that add up.
//
// Bare numbers without a unit are rejected (except a plain "0"), because "30" as a timeout would
// be ambiguous and we are not going to guess.
//
// The parser accumulates in i128 instead of i64, because it's easy for things to overflow when working
// with nanoseconds.
parse_duration :: proc(spec: string) -> (d: time.Duration, err: Duration_Error) {
	if len(spec) == 0 {
		return 0, .Empty
	}

	s := spec
	neg := s[0] == '-'
	if s[0] == '-' || s[0] == '+' {
		s = s[1:]
	}

	if s == "0" {
		return 0, .None
	}
	if len(s) == 0 {
		return 0, .Invalid_Format
	}

	total: i128 = 0
	max_abs: i128 = i128(max(i64))
	if neg {
		max_abs += 1
	}

	for len(s) > 0 {
		// 1. Consume the numeric part
		int_part, frac_part, frac_scale, n_consumed, num_err := consume_number(s, max_abs)
		if num_err != .None do return 0, num_err
		s = s[n_consumed:]

		// 2. Consume the unit part
		unit_str, u_consumed := consume_unit(s)
		if u_consumed == 0 do return 0, .Invalid_Format
		s = s[u_consumed:]

		unit_nanos, unit_ok := lookup_unit_nanos(unit_str)
		if !unit_ok do return 0, .Unknown_Unit

		// 3. Calculate nanoseconds for the segment
		seg_nanos, calc_err := calculate_segment_nanos(int_part, frac_part, frac_scale, unit_nanos, max_abs)
		if calc_err != .None do return 0, calc_err

		// 4. Add to total
		if total > max_abs - seg_nanos {
			return 0, .Overflow
		}
		total += seg_nanos
	}

	if neg {
		return time.Duration(-total), .None
	}
	return time.Duration(total), .None
}

// ------------------------------------------------------------------------------------------------
// Finds a number from the beginning of the string, returns the integer and fraction parts, the scale
// of the fraction and how many characters it read.
consume_number :: proc(s: string, max_abs: i128) -> (int_part: i128, frac_part: i128, frac_scale: i128, consumed: int, err: Duration_Error) {
	has_int, has_frac := false, false
	frac_scale = 1
	i := 0

	// Integer digits
	for i < len(s) && s[i] >= '0' && s[i] <= '9' {
		has_int = true
		digit := i128(s[i] - '0')
		if int_part > (max_abs - digit) / 10 {
			return 0, 0, 1, i, .Overflow
		}
		int_part = int_part * 10 + digit
		i += 1
	}

	// Fractional digits
	if i < len(s) && s[i] == '.' {
		i += 1
		for i < len(s) && s[i] >= '0' && s[i] <= '9' {
			has_frac = true
			if frac_scale <= 1_000_000_000_000 {
				frac_part = frac_part * 10 + i128(s[i] - '0')
				frac_scale *= 10
			}
			i += 1
		}
	}

	if !has_int && !has_frac {
		return 0, 0, 1, i, .Invalid_Format
	}

	return int_part, frac_part, frac_scale, i, .None
}

// ------------------------------------------------------------------------------------------------
// Reads units like 'ms' after a number.
// Keeps going until it finds a breaking character like a number, decimal or the end of the string.
consume_unit :: proc(s: string) -> (unit_str: string, consumed: int) {
	i := 0
	for i < len(s) && !(s[i] >= '0' && s[i] <= '9') && s[i] != '.' {
		i += 1
	}
	return s[:i], i
}

// ------------------------------------------------------------------------------------------------
// Uses the integer, fraction and unit multiplier to calculate the total nanoseconds for a segment.
//
// Will error if the calculated value exceeds whatever can safely be stored in an i128.
calculate_segment_nanos :: proc(int_part, frac_part, frac_scale, unit_nanos, max_abs: i128) -> (nanos: i128, err: Duration_Error) {
	if int_part > max_abs / unit_nanos {
		return 0, .Overflow
	}
	seg_nanos := int_part * unit_nanos

	if frac_part > 0 {
		frac_nanos := (frac_part * unit_nanos) / frac_scale
		if seg_nanos > max_abs - frac_nanos {
			return 0, .Overflow
		}
		seg_nanos += frac_nanos
	}

	return seg_nanos, .None
}
