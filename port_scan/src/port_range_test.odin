// Unit tests for inclusive port range parsing/formatting and Go style duration parsing.
//
// Odin testing idioms shown here:
// * Procedures marked @(test) are discovered automatically by `odin test src`.
// * Table driven cases use a local `Case :: struct` and a stack allocated `[?]Case` array.
// * Zero heap allocations occur in these tests, verified by Odin's tracking allocator.
package main

import "core:testing"
import "core:time"

// ================================================================================================
// Port Range and Duration Tests

@(test)
test_parse_port_range :: proc(t: ^testing.T) {
	Case :: struct {
		name:     string,
		spec:     string,
		want:     Port_Range,
		want_err: bool,
	}

	cases := [?]Case{
		{name = "standard range", spec = "1-1024", want = Port_Range{start = 1, end = 1024}},
		{name = "full range", spec = "1-65535", want = Port_Range{start = 1, end = 65535}},
		{name = "equal bounds", spec = "80-80", want = Port_Range{start = 80, end = 80}},
		{name = "single port", spec = "80", want = Port_Range{start = 80, end = 80}},
		{name = "min single port", spec = "1", want = Port_Range{start = 1, end = 1}},
		{name = "max single port", spec = "65535", want = Port_Range{start = 65535, end = 65535}},
		{name = "empty", spec = "", want_err = true},
		{name = "zero port", spec = "0", want_err = true},
		{name = "port above max", spec = "65536", want_err = true},
		{name = "start zero", spec = "0-80", want_err = true},
		{name = "end above max", spec = "1-65536", want_err = true},
		{name = "reversed range", spec = "100-50", want_err = true},
		{name = "missing start", spec = "-80", want_err = true},
		{name = "missing end", spec = "80-", want_err = true},
		{name = "extra separator", spec = "1-2-3", want_err = true},
		{name = "non numeric", spec = "abc", want_err = true},
		{name = "non numeric end", spec = "80-abc", want_err = true},
		{name = "non numeric start", spec = "abc-80", want_err = true},
	}

	for tc in cases {
		got, err := parse_port_range(tc.spec)
		if tc.want_err {
			testing.expectf(t, err != .None, "%s: expected error for %q, got %v", tc.name, tc.spec, got)
		} else {
			testing.expectf(t, err == .None, "%s: unexpected error %v for %q", tc.name, err, tc.spec)
			testing.expect_value(t, got, tc.want)
		}
	}
}

@(test)
test_port_range_helpers :: proc(t: ^testing.T) {
	Case :: struct {
		r:        Port_Range,
		want_len: int,
		want_str: string,
	}

	cases := [?]Case{
		{r = Port_Range{start = 80, end = 80}, want_len = 1, want_str = "80"},
		{r = Port_Range{start = 1, end = 1024}, want_len = 1024, want_str = "1-1024"},
		{r = Port_Range{start = 100, end = 50}, want_len = 0, want_str = "100-50"},
	}

	buf: [32]u8
	for tc in cases {
		testing.expect_value(t, port_range_len(tc.r), tc.want_len)
		testing.expect_value(t, port_range_format(tc.r, buf[:]), tc.want_str)
	}
}

@(test)
test_parse_duration :: proc(t: ^testing.T) {
	Case :: struct {
		spec:     string,
		want:     time.Duration,
		want_err: bool,
	}

	cases := [?]Case{
		{spec = "0", want = 0},
		{spec = "0s", want = 0},
		{spec = "500ms", want = 500 * time.Millisecond},
		{spec = "1s", want = time.Second},
		{spec = "1.5s", want = 1500 * time.Millisecond},
		{spec = "1m30s", want = 90 * time.Second},
		{spec = "250us", want = 250 * time.Microsecond},
		{spec = "250µs", want = 250 * time.Microsecond},
		{spec = "2h", want = 2 * time.Hour},
		{spec = "-1s", want = -time.Second},
		{spec = "", want_err = true},
		{spec = "10", want_err = true},
		{spec = "10x", want_err = true},
		{spec = "abc", want_err = true},
		{spec = "-", want_err = true},
	}

	for tc in cases {
		got, err := parse_duration(tc.spec)
		if tc.want_err {
			testing.expectf(t, err != .None, "expected error for %q, got %v", tc.spec, got)
		} else {
			testing.expectf(t, err == .None, "unexpected error %v for %q", err, tc.spec)
			testing.expect_value(t, got, tc.want)
		}
	}
}
