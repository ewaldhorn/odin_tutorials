package main

import "core:testing"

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
