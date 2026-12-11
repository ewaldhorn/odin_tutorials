package main

import "core:testing"
import "core:time"

// ================================================================================================
// Lookup Tests

// ------------------------------------------------------------------------------------------------
// Smoke tests for looking up nanoseconds per unit. Not exhaustive, just here to ensure my
// logic works when I refactor.
@(test)
test_lookup_unit_nanos :: proc(t: ^testing.T) {

	Result :: struct {
		nanos: i128,
		ok:    bool,
	}

	Case :: struct {
		name: string,
		spec: string,
		want: Result,
	}

	cases := [?]Case {
		{name = "ns", spec = "ns", want = Result{nanos = 1, ok = true}},
		{name = "us", spec = "us", want = Result{nanos = 1_000, ok = true}},
		{name = "s", spec = "s", want = Result{nanos = 1_000_000_000, ok = true}},
		{name = "m", spec = "m", want = Result{nanos = 60 * 1_000_000_000, ok = true}},
		{name = "1s", spec = "1s", want = Result{nanos = 0, ok = false}},
	}

	for tc in cases {
		got, ok := lookup_unit_nanos(tc.spec)
		testing.expect_value(t, got, tc.want.nanos)
		testing.expect_value(t, ok, tc.want.ok)
	}
}

// ================================================================================================
// Duration Parsing Tests

// ------------------------------------------------------------------------------------------------
// Bit of a more exhaustive test for duration parsing.
//
// There's so much that can go wrong, I'm trying to be thorough here.
@(test)
test_parse_duration :: proc(t: ^testing.T) {
	Case :: struct {
		spec:     string,
		want:     time.Duration,
		want_err: Duration_Error,
	}

	cases := [?]Case{
		{spec = "", want_err = .Empty},
		{spec = "0", want = 0},
		{spec = "-0", want = 0},
		{spec = "+0", want = 0},
		{spec = "+", want_err = .Invalid_Format},
		{spec = "-", want_err = .Invalid_Format},
		{spec = "30", want_err = .Invalid_Format},
		{spec = "s", want_err = .Invalid_Format},
		{spec = ".", want_err = .Invalid_Format},
		{spec = "5.", want_err = .Invalid_Format},
		{spec = " 5s", want_err = .Invalid_Format},
		{spec = "5ns", want = 5},
		{spec = "250us", want = 250_000},
		{spec = "1µs", want = 1_000},
		{spec = "1μs", want = 1_000},
		{spec = "500ms", want = 500_000_000},
		{spec = "5s", want = 5_000_000_000},
		{spec = "2m", want = 120_000_000_000},
		{spec = "2h", want = 7_200_000_000_000},
		{spec = "1.5s", want = 1_500_000_000},
		{spec = ".5s", want = 500_000_000},
		{spec = "0.000000001h", want = 3_600},
		{spec = "1m30s", want = 90_000_000_000},
		{spec = "1h2m3s", want = 3_723_000_000_000},
		{spec = "-1m30s", want = -90_000_000_000},
		{spec = "+2h", want = 7_200_000_000_000},
		{spec = "0s", want = 0},
		{spec = "5x", want_err = .Unknown_Unit},
		{spec = "5sec", want_err = .Unknown_Unit},
		{spec = "5 s", want_err = .Unknown_Unit},
		{spec = "9223372036854775807ns", want = 9_223_372_036_854_775_807},
		{spec = "9223372036854775808ns", want_err = .Overflow},
		{spec = "-9223372036854775808ns", want = -9_223_372_036_854_775_808},
		{spec = "-9223372036854775809ns", want_err = .Overflow},
		{spec = "9223372036854775807ns1s", want_err = .Overflow},
		{spec = "3000000h", want_err = .Overflow},
	}

	for tc in cases {
		got, got_err := parse_duration(tc.spec)
		testing.expectf(t, got == tc.want, "%q: expected duration %v, got %v", tc.spec, tc.want, got)
		testing.expectf(t, got_err == tc.want_err, "%q: expected error %v, got %v", tc.spec, tc.want_err, got_err)
	}
}

// ------------------------------------------------------------------------------------------------
// Consuming a number can be surprisingly challenging. You and I can just look at something and know
// it's a number or not... The poor computer, not so much.
//
// Check that we can read integers, the fractions, leading and trailing periods and of course the
// limits.
@(test)
test_consume_number :: proc(t: ^testing.T) {
	Case :: struct {
		spec:          string,
		max_abs:       i128,
		want_int:      i128,
		want_frac:     i128,
		want_scale:    i128,
		want_consumed: int,
		want_err:      Duration_Error,
	}

	big := i128(max(i64))

	cases := [?]Case{
		{spec = "123ms", max_abs = big, want_int = 123, want_scale = 1, want_consumed = 3},
		{spec = "0", max_abs = big, want_int = 0, want_scale = 1, want_consumed = 1},
		{spec = "1.5h", max_abs = big, want_int = 1, want_frac = 5, want_scale = 10, want_consumed = 3},
		{spec = ".5s", max_abs = big, want_int = 0, want_frac = 5, want_scale = 10, want_consumed = 2},
		{spec = "1.", max_abs = big, want_int = 1, want_scale = 1, want_consumed = 2},
		{spec = "", max_abs = big, want_err = .Invalid_Format},
		{spec = ".", max_abs = big, want_err = .Invalid_Format},
		{spec = "abc", max_abs = big, want_err = .Invalid_Format},
		{spec = "9223372036854775808", max_abs = big, want_err = .Overflow},
		{spec = "250", max_abs = 100, want_err = .Overflow},
		{spec = "0.123456789012345", max_abs = big, want_int = 0, want_frac = 1_234_567_890_123, want_scale = 10_000_000_000_000, want_consumed = 17},
	}

	for tc in cases {
		got_int, got_frac, got_scale, got_consumed, got_err := consume_number(tc.spec, tc.max_abs)
		if tc.want_err != .None {
			testing.expectf(t, got_err == tc.want_err, "%q: expected error %v, got %v", tc.spec, tc.want_err, got_err)
			continue
		}
		testing.expectf(t, got_err == .None, "%q: unexpected error %v", tc.spec, got_err)
		testing.expect_value(t, got_int, tc.want_int)
		testing.expect_value(t, got_frac, tc.want_frac)
		testing.expect_value(t, got_scale, tc.want_scale)
		testing.expect_value(t, got_consumed, tc.want_consumed)
	}
}

// ------------------------------------------------------------------------------------------------
// consume_unit must not parse numbers or periods and definitely should not return a unit if it
// did not actually read one.
@(test)
test_consume_unit :: proc(t: ^testing.T) {
	Case :: struct {
		spec:          string,
		want_unit:     string,
		want_consumed: int,
	}

	cases := [?]Case{
		{spec = "ms", want_unit = "ms", want_consumed = 2},
		{spec = "s", want_unit = "s", want_consumed = 1},
		{spec = "sec", want_unit = "sec", want_consumed = 3},
		{spec = "µs", want_unit = "µs", want_consumed = 3}, // again, DIFFERENT unicode chars
		{spec = "μs", want_unit = "μs", want_consumed = 3}, // they just look the same on screen
		{spec = "", want_unit = "", want_consumed = 0},
		{spec = "30s", want_unit = "", want_consumed = 0},
		{spec = ".5", want_unit = "", want_consumed = 0},
	}

	for tc in cases {
		got_unit, got_consumed := consume_unit(tc.spec)
		testing.expectf(t, got_unit == tc.want_unit, "%q: expected unit %q, got %q", tc.spec, tc.want_unit, got_unit)
		testing.expect_value(t, got_consumed, tc.want_consumed)
	}
}

// ------------------------------------------------------------------------------------------------
// calculate_segment_nanos needs a lot of boundary tests. This is the one part I'm still not
// entirely sure is tested properly.
@(test)
test_calculate_segment_nanos :: proc(t: ^testing.T) {
	Case :: struct {
		int_part:   i128,
		frac_part:  i128,
		frac_scale: i128,
		unit_nanos: i128,
		max_abs:    i128,
		want:       i128,
		want_err:   Duration_Error,
	}

	big := i128(max(i64))

	cases := [?]Case{
		{int_part = 5, frac_scale = 1, unit_nanos = 1_000_000_000, max_abs = big, want = 5_000_000_000},
		{int_part = 1, frac_part = 5, frac_scale = 10, unit_nanos = 1_000_000_000, max_abs = big, want = 1_500_000_000},
		{int_part = 0, frac_part = 5, frac_scale = 10, unit_nanos = 1_000_000_000, max_abs = big, want = 500_000_000},
		{int_part = 1, frac_part = 1, frac_scale = 3, unit_nanos = 1_000_000_000, max_abs = big, want = 1_333_333_333},
		{int_part = 0, frac_scale = 1, unit_nanos = 1_000_000_000, max_abs = big, want = 0},
		{int_part = big, frac_scale = 1, unit_nanos = 1, max_abs = big, want = big},
		{int_part = big, frac_scale = 1, unit_nanos = 2, max_abs = big, want_err = .Overflow},
		{int_part = 3_000_000, frac_scale = 1, unit_nanos = 3_600_000_000_000, max_abs = big, want_err = .Overflow},
		{int_part = 998, frac_part = 5, frac_scale = 2, unit_nanos = 1, max_abs = 1000, want = 1000},
		{int_part = 999, frac_part = 5, frac_scale = 2, unit_nanos = 1, max_abs = 1000, want_err = .Overflow},
	}

	for tc in cases {
		got, got_err := calculate_segment_nanos(tc.int_part, tc.frac_part, tc.frac_scale, tc.unit_nanos, tc.max_abs)
		if tc.want_err != .None {
			testing.expectf(t, got_err == tc.want_err, "(%v, %v, %v, %v): expected error %v, got %v", tc.int_part, tc.frac_part, tc.frac_scale, tc.unit_nanos, tc.want_err, got_err)
			continue
		}
		testing.expectf(t, got_err == .None, "(%v, %v, %v, %v): unexpected error %v", tc.int_part, tc.frac_part, tc.frac_scale, tc.unit_nanos, got_err)
		testing.expect_value(t, got, tc.want)
	}
}
