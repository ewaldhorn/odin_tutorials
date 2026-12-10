// Unit and local integration tests for host resolution and concurrent port scanning.
//
// Odin testing idioms shown here:
// * `when ODIN_TEST` wraps test doubles (Fake_Probe_Data, Fake_Lookup_Data) so they are excluded
//   from production binaries built with `odin build`.
// * `@require import "core:sync"` keeps `-vet` happy during `odin build` when `when ODIN_TEST` is false.
// * `testing.set_fail_timeout()` guards threaded or socket tests against deadlocks.
// * Loopback `net.listen_tcp` tests verify real POSIX non blocking connect() + poll() behavior.
package main

import "core:net"
@require import "core:sync"
import "core:testing"
import "core:time"

// ================================================================================================
// Test Doubles (Compiled Only Under `odin test`)

when ODIN_TEST {
	Fake_Probe_Data :: struct {
		open_ports:   []int,
		cancel_after: int,
		probed_count: int,
	}

	fake_probe_proc :: proc(
		_:         Resolved_Host,
		port:      int,
		_:         time.Duration,
		cancel:    ^Cancel_Flag,
		user_data: rawptr,
	) -> bool {
		data := (^Fake_Probe_Data)(user_data)
		if data == nil {
			return false
		}

		seen := sync.atomic_add(&data.probed_count, 1) + 1
		if data.cancel_after > 0 && seen >= data.cancel_after {
			cancel_flag_set(cancel)
		}

		for open_port in data.open_ports {
			if port == open_port {
				return true
			}
		}
		return false
	}

	Fake_Lookup_Data :: struct {
		called:       int,
		host:         Resolved_Host,
		err:          Resolve_Error,
		cancel_on_fn: bool,
	}

	fake_lookup_proc :: proc(
		cancel:    ^Cancel_Flag,
		_:         string,
		user_data: rawptr,
	) -> (host: Resolved_Host, err: Resolve_Error) {
		data := (^Fake_Lookup_Data)(user_data)
		if data == nil {
			return {}, .Lookup_Failed
		}

		sync.atomic_add(&data.called, 1)
		if data.cancel_on_fn {
			cancel_flag_set(cancel)
		}
		return data.host, data.err
	}

	make_test_host :: proc(ip: string) -> Resolved_Host {
		host: Resolved_Host
		host.family = .INET
		host.addr_len = size_of(host.addr)
		copy(host.ip_buf[:], ip)
		host.ip_len = len(ip)
		return host
	}

	@(test)
	test_scan_with_fake_probe_sorted :: proc(t: ^testing.T) {
		testing.set_fail_timeout(t, 2 * time.Second)
		cancel: Cancel_Flag

		// Supply unsorted open ports (including one outside the 1..=200 range).
		open_ports := [?]int{180, 22, 443, 80}
		fake_data := Fake_Probe_Data {
			open_ports = open_ports[:],
		}

		got := scan(&cancel, Scan_Config {
			host       = make_test_host("192.0.2.10"),
			ports      = Port_Range{start = 1, end = 200},
			workers    = 8,
			timeout    = 100 * time.Millisecond,
			probe      = fake_probe_proc,
			probe_data = &fake_data,
		})
		defer delete(got)

		testing.expect_value(t, fake_data.probed_count, 200)
		testing.expect_value(t, len(got), 3)
		if len(got) == 3 {
			testing.expect_value(t, got[0], 22)
			testing.expect_value(t, got[1], 80)
			testing.expect_value(t, got[2], 180)
		}
	}

	@(test)
	test_scan_mid_scan_cancellation :: proc(t: ^testing.T) {
		testing.set_fail_timeout(t, 2 * time.Second)
		cancel: Cancel_Flag

		open_ports := [?]int{1, 2, 499}
		fake_data := Fake_Probe_Data {
			open_ports   = open_ports[:],
			cancel_after = 5,
		}

		got := scan(&cancel, Scan_Config {
			host       = make_test_host("192.0.2.10"),
			ports      = Port_Range{start = 1, end = 500},
			workers    = 4,
			timeout    = 100 * time.Millisecond,
			probe      = fake_probe_proc,
			probe_data = &fake_data,
		})
		defer delete(got)

		testing.expect(t, is_canceled(&cancel), "expected cancel flag to be set mid scan")
		testing.expectf(t, fake_data.probed_count < 500, "expected early stop, probed %d ports", fake_data.probed_count)
	}

	@(test)
	test_resolve_host_with_fake_lookup :: proc(t: ^testing.T) {
		cancel: Cancel_Flag

		// Success path delegates hostname resolution to the injected lookup proc.
		ok_data := Fake_Lookup_Data {
			host = make_test_host("203.0.113.5"),
			err  = .None,
		}
		host, err := resolve_host(&cancel, "example.test", fake_lookup_proc, &ok_data)
		testing.expect_value(t, err, Resolve_Error.None)
		testing.expect_value(t, ok_data.called, 1)
		testing.expect_value(t, resolved_host_ip(&host), "203.0.113.5")

		// Error path surfaces lookup failures cleanly.
		fail_data := Fake_Lookup_Data {
			err = .No_Addresses,
		}
		_, fail_err := resolve_host(&cancel, "missing.test", fake_lookup_proc, &fail_data)
		testing.expect_value(t, fail_err, Resolve_Error.No_Addresses)
		testing.expect_value(t, fail_data.called, 1)

		// Pre canceled flag returns .Canceled without calling lookup at all.
		canceled := Cancel_Flag{canceled = true}
		skipped_data := Fake_Lookup_Data {
			host = make_test_host("203.0.113.5"),
			err  = .None,
		}
		_, canceled_err := resolve_host(&canceled, "example.test", fake_lookup_proc, &skipped_data)
		testing.expect_value(t, canceled_err, Resolve_Error.Canceled)
		testing.expect_value(t, skipped_data.called, 0)
	}
}

// ================================================================================================
// Resolver and Scanner Tests

@(test)
test_resolve_host :: proc(t: ^testing.T) {
	Case :: struct {
		name:     string,
		target:   string,
		want_ip:  string,
		want_err: bool,
	}

	cases := [?]Case{
		{name = "ipv4 loopback", target = "127.0.0.1", want_ip = "127.0.0.1"},
		{name = "ipv6 loopback", target = "::1", want_ip = "::1"},
		{name = "bracketed ipv6 loopback", target = "[::1]", want_ip = "::1"},
		{name = "ipv6 with zone", target = "fe80::1%en0", want_ip = "fe80::1%en0"},
		{name = "trimmed ipv4", target = " 127.0.0.1 ", want_ip = "127.0.0.1"},
		{name = "empty", target = "", want_err = true},
		{name = "whitespace", target = "   ", want_err = true},
		{name = "port only", target = ":80", want_err = true},
		{name = "ipv4 with port", target = "127.0.0.1:80", want_err = true},
		{name = "ipv6 with port", target = "[::1]:80", want_err = true},
		{name = "empty brackets", target = "[]", want_err = true},
	}

	cancel: Cancel_Flag
	for tc in cases {
		host, err := resolve_host(&cancel, tc.target)
		if tc.want_err {
			testing.expectf(t, err != .None, "%s: expected error for %q", tc.name, tc.target)
		} else {
			testing.expectf(t, err == .None, "%s: unexpected error %v for %q", tc.name, err, tc.target)
			testing.expect_value(t, resolved_host_ip(&host), tc.want_ip)
		}
	}

	// Verify hostname lookup works on localhost.
	host, err := resolve_host(&cancel, "localhost")
	testing.expect_value(t, err, Resolve_Error.None)
	testing.expect(t, len(resolved_host_ip(&host)) > 0, "expected resolved localhost IP")
}

@(test)
test_scan :: proc(t: ^testing.T) {
	testing.set_fail_timeout(t, 5 * time.Second)
	cancel: Cancel_Flag
	host, res_err := resolve_host(&cancel, "127.0.0.1")
	testing.expect_value(t, res_err, Resolve_Error.None)

	// Bind two listeners on ephemeral ports; keep one open and close the other immediately.
	ln1, err1 := net.listen_tcp({net.IP4_Loopback, 0})
	testing.expectf(t, err1 == nil, "listen open port failed: %v", err1)
	if err1 != nil {
		return
	}
	defer net.close(ln1)

	ep1, ep1_err := net.bound_endpoint(ln1)
	testing.expectf(t, ep1_err == nil, "bound_endpoint failed: %v", ep1_err)
	open_port := ep1.port

	ln2, err2 := net.listen_tcp({net.IP4_Loopback, 0})
	testing.expectf(t, err2 == nil, "listen temporary port failed: %v", err2)
	if err2 != nil {
		return
	}
	ep2, ep2_err := net.bound_endpoint(ln2)
	testing.expectf(t, ep2_err == nil, "bound_endpoint failed: %v", ep2_err)
	closed_port := ep2.port
	net.close(ln2)

	// Open port should be detected.
	got_open := scan(&cancel, Scan_Config {
		host    = host,
		ports   = Port_Range{start = open_port, end = open_port},
		workers = 4,
		timeout = time.Second,
	})
	defer delete(got_open)
	testing.expect_value(t, len(got_open), 1)
	if len(got_open) == 1 {
		testing.expect_value(t, got_open[0], open_port)
	}

	// Closed port should not be reported.
	got_closed := scan(&cancel, Scan_Config {
		host    = host,
		ports   = Port_Range{start = closed_port, end = closed_port},
		workers = 4,
		timeout = 200 * time.Millisecond,
	})
	defer delete(got_closed)
	testing.expect_value(t, len(got_closed), 0)

	// Pre canceled scan should stop immediately without returning results.
	canceled := Cancel_Flag{canceled = true}
	got_canceled := scan(&canceled, Scan_Config {
		host    = host,
		ports   = Port_Range{start = open_port, end = open_port},
		workers = 4,
		timeout = time.Second,
	})
	defer delete(got_canceled)
	testing.expect_value(t, len(got_canceled), 0)

	// Reversed empty range should return zero results.
	got_empty := scan(&cancel, Scan_Config {
		host    = host,
		ports   = Port_Range{start = 100, end = 50},
		workers = 4,
		timeout = time.Second,
	})
	defer delete(got_empty)
	testing.expect_value(t, len(got_empty), 0)

	// Multi worker scan across a small range including our open port should find and sort results.
	range_start := max(1, open_port - 2)
	range_end := min(MAX_PORT, open_port + 2)
	got_multi := scan(&cancel, Scan_Config {
		host    = host,
		ports   = Port_Range{start = range_start, end = range_end},
		workers = 3,
		timeout = 200 * time.Millisecond,
	})
	defer delete(got_multi)
	found_open := false
	for i in 0 ..< len(got_multi) {
		if got_multi[i] == open_port {
			found_open = true
		}
		if i > 0 {
			testing.expect(t, got_multi[i - 1] < got_multi[i], "expected sorted open ports")
		}
	}
	testing.expect(t, found_open, "expected open_port inside multi worker scan results")
}
