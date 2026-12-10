// Go compatible duration string parser for CLI timeout values.
//
// Odin's core:time.Duration is a distinct i64 measuring nanoseconds, just like Go's time.Duration.
// Because core:time does not ship a string parser for compound duration syntax like "1m30s" or
// "500ms", we implement one directly with overflow safe i128 intermediate math.
package main

import "core:time"

// ================================================================================================
// Duration Parsing

Duration_Error :: enum {
	None,
	Empty,
	Invalid_Format,
	Unknown_Unit,
	Overflow,
}

// Unit_Entry pairs a duration suffix string with its length in nanoseconds.
@(private="file")
Unit_Entry :: struct {
	suffix: string,
	nanos:  i128,
}

// Both U+00B5 (micro sign) and U+03BC (Greek small letter mu) are supported alongside "us" so
// copied CLI snippets work regardless of which micro character they contain.
@(private="file")
UNIT_TABLE := [?]Unit_Entry{
	{"ns", 1},
	{"us", 1_000},
	{"µs", 1_000},
	{"μs", 1_000},
	{"ms", 1_000_000},
	{"s",  1_000_000_000},
	{"m",  60 * 1_000_000_000},
	{"h",  3600 * 1_000_000_000},
}

// lookup_unit_nanos returns the nanosecond multiplier for a recognized duration unit suffix.
@(private="file")
lookup_unit_nanos :: proc(unit: string) -> (nanos: i128, ok: bool) {
	for entry in UNIT_TABLE {
		if entry.suffix == unit {
			return entry.nanos, true
		}
	}
	return 0, false
}

// parse_duration parses a Go style duration string such as "500ms", "1.5s", or "1m30s".
//
// Grammar: `[+|-](0 | (<int>[.<frac>]<unit>)+)` where `<unit>` is one of ns, us, µs, μs, ms, s,
// m, or h. Bare numbers without units (other than "0") are rejected. Using i128 accumulators
// keeps nanosecond multiplication exact and makes 64 bit signed overflow checks straightforward.
parse_duration :: proc(spec: string) -> (d: time.Duration, err: Duration_Error) {
	if len(spec) == 0 {
		return 0, .Empty
	}

	s := spec
	neg := false
	if s[0] == '-' || s[0] == '+' {
		neg = s[0] == '-'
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
		// Two's complement minimum i64 magnitude is max(i64) + 1.
		max_abs += 1
	}

	i := 0
	for i < len(s) {
		has_int := false
		has_frac := false
		int_part: i128 = 0

		// Consume integer digits before any decimal point.
		for i < len(s) && s[i] >= '0' && s[i] <= '9' {
			has_int = true
			digit := i128(s[i] - '0')
			if int_part > (max_abs - digit) / 10 {
				return 0, .Overflow
			}
			int_part = int_part * 10 + digit
			i += 1
		}

		// Consume optional fractional digits after '.'.
		frac_part: i128 = 0
		frac_scale: i128 = 1
		if i < len(s) && s[i] == '.' {
			i += 1
			for i < len(s) && s[i] >= '0' && s[i] <= '9' {
				has_frac = true
				// Cap fractional scale once past nanosecond precision so extra trailing digits
				// cannot overflow frac_part or frac_scale.
				if frac_scale <= 1_000_000_000_000 {
					frac_part = frac_part * 10 + i128(s[i] - '0')
					frac_scale *= 10
				}
				i += 1
			}
		}

		if !has_int && !has_frac {
			return 0, .Invalid_Format
		}

		// Consume the unit suffix up to the next numeric segment or end of string.
		unit_start := i
		for i < len(s) && !(s[i] >= '0' && s[i] <= '9') && s[i] != '.' {
			i += 1
		}
		if i == unit_start {
			return 0, .Invalid_Format
		}

		unit_str := s[unit_start:i]
		unit_nanos, unit_ok := lookup_unit_nanos(unit_str)
		if !unit_ok {
			return 0, .Unknown_Unit
		}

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
