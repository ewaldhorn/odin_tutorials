// End to end and validation tests for the CLI runner (run()). A few Odin testing idioms worth
// stealing from this file:
// * `strings.builder_make()` + `defer strings.builder_destroy()` captures stdout and stderr in
//   memory via `strings.to_writer()`, with zero leaks under `ODIN_TEST_FAIL_ON_BAD_MEMORY=true`.
// * Real loopback socket tests verify full argument parsing, local scanning, and output formatting
//   without ever leaving the machine.
// * The `Run_Deps` tests inject Fake_Lookup_Data and Fake_Probe_Data to cover DNS failure, host
//   resolution cancellation, and sorted CLI output deterministically, no network required.
package main

import "core:fmt"
import "core:net"
import "core:strings"
import "core:testing"

// ================================================================================================
// CLI Runner Tests

// The smallest possible end to end run: ask for help, expect exit code 0 and a Usage header on
// stderr. If this ever breaks, nothing else matters, because users will never figure out the flags.
@(test)
test_run_cli_help :: proc(t: ^testing.T) {
	stdout_buf := strings.builder_make()
	defer strings.builder_destroy(&stdout_buf)
	stderr_buf := strings.builder_make()
	defer strings.builder_destroy(&stderr_buf)

	cancel: Cancel_Flag
	code := run(
		&cancel,
		{"-h"},
		strings.to_writer(&stdout_buf),
		strings.to_writer(&stderr_buf),
	)
	testing.expect_value(t, code, 0)

	stderr_str := strings.to_string(stderr_buf)
	testing.expect(t, strings.contains(stderr_str, "Usage:"), "expected Usage header in stderr")
	testing.expect(t, strings.contains(stderr_str, "port_scan"), "expected program name in stderr")
}

// ------------------------------------------------------------------------------------------------
// A table driven sweep of bad inputs: positional args, zero or negative workers and timeouts,
// garbage durations, out of range ports, empty or whitespace targets, and host:port strings. Each
// case pins the exact exit code (2 for flag problems, 1 for resolution problems), which is what
// keeps the CLI contract honest as the code changes around it.
@(test)
test_run_cli_validation :: proc(t: ^testing.T) {
	Case :: struct {
		name:      string,
		args:      []string,
		want_code: int,
	}

	cases := [?]Case{
		{name = "positional arg", args = {"127.0.0.1"}, want_code = 2},
		{name = "zero workers", args = {"-workers", "0"}, want_code = 2},
		{name = "zero timeout", args = {"-timeout", "0s"}, want_code = 2},
		{name = "negative timeout", args = {"-timeout", "-1s"}, want_code = 2},
		{name = "invalid duration", args = {"-timeout", "nope"}, want_code = 2},
		{name = "invalid ports", args = {"-ports", "99999"}, want_code = 2},
		{name = "empty target", args = {"-target", ""}, want_code = 2},
		{name = "whitespace target", args = {"-target", "   "}, want_code = 1},
		{name = "target with port", args = {"-target", "127.0.0.1:80"}, want_code = 1},
	}

	for tc in cases {
		stdout_buf := strings.builder_make()
		stderr_buf := strings.builder_make()

		cancel: Cancel_Flag
		code := run(
			&cancel,
			tc.args,
			strings.to_writer(&stdout_buf),
			strings.to_writer(&stderr_buf),
		)
		testing.expectf(
			t,
			code == tc.want_code,
			"%s: run() = %d, want %d (stderr: %q)",
			tc.name,
			code,
			tc.want_code,
			strings.to_string(stderr_buf),
		)

		strings.builder_destroy(&stdout_buf)
		strings.builder_destroy(&stderr_buf)
	}
}

// ------------------------------------------------------------------------------------------------
// The real deal: open an actual TCP listener on a random loopback port, scan exactly that one
// port through run(), and compare the full stdout line byte for byte. This exercises argument
// parsing, resolution of "127.0.0.1", the scanner's connect path, and output formatting together,
// all without touching anything outside this machine.
@(test)
test_run_cli_end_to_end_local_scan :: proc(t: ^testing.T) {
	ln, err := net.listen_tcp({net.IP4_Loopback, 0})
	testing.expectf(t, err == nil, "listen failed: %v", err)
	if err != nil {
		return
	}
	defer net.close(ln)

	ep, ep_err := net.bound_endpoint(ln)
	testing.expectf(t, ep_err == nil, "bound_endpoint failed: %v", ep_err)
	port := ep.port

	port_str := fmt.tprintf("%d", port)
	args := [?]string{
		"-target", "127.0.0.1",
		"-ports", port_str,
		"-workers", "4",
		"-timeout", "1s",
	}

	stdout_buf := strings.builder_make()
	defer strings.builder_destroy(&stdout_buf)
	stderr_buf := strings.builder_make()
	defer strings.builder_destroy(&stderr_buf)

	cancel: Cancel_Flag
	code := run(
		&cancel,
		args[:],
		strings.to_writer(&stdout_buf),
		strings.to_writer(&stderr_buf),
	)
	testing.expect_value(t, code, 0)

	want_out := fmt.tprintf("Open ports on 127.0.0.1 (%d): [%d]\n", port, port)
	testing.expect_value(t, strings.to_string(stdout_buf), want_out)
}

// ------------------------------------------------------------------------------------------------
// Pre-cancel the flag before run() even starts and check that we exit 130 with the "interrupted;
// partial results" message. Cheap insurance that cancellation is honored on every path, not just
// mid-scan.
@(test)
test_run_cli_canceled :: proc(t: ^testing.T) {
	stdout_buf := strings.builder_make()
	defer strings.builder_destroy(&stdout_buf)
	stderr_buf := strings.builder_make()
	defer strings.builder_destroy(&stderr_buf)

	cancel := Cancel_Flag{canceled = true}
	args := [?]string{"-target", "127.0.0.1", "-ports", "1-10"}
	code := run(
		&cancel,
		args[:],
		strings.to_writer(&stdout_buf),
		strings.to_writer(&stderr_buf),
	)
	testing.expect_value(t, code, 130)
	testing.expect(
		t,
		strings.contains(strings.to_string(stderr_buf), "interrupted; partial results"),
		"expected interruption message in stderr",
	)
}

// ------------------------------------------------------------------------------------------------
// The tests below need the fake lookup and probe doubles from scanner_test.odin, which only exist
// when building under `odin test`. Wrapping them in `when ODIN_TEST` keeps a normal build free of
// any test scaffolding while still letting these cases run with ./test.sh.
when ODIN_TEST {
	// The full CLI flow with everything faked out: fake DNS resolves "example.test", the fake probe
	// reports 80, 22, and 443 as open. We then check the exit code, that lookup ran exactly once,
	// that all 100 ports were probed, and that stdout shows the sorted subset [22, 80]. This is the
	// test that proves Run_Deps injection actually works end to end.
	@(test)
	test_run_cli_with_fake_deps :: proc(t: ^testing.T) {
		stdout_buf := strings.builder_make()
		defer strings.builder_destroy(&stdout_buf)
		stderr_buf := strings.builder_make()
		defer strings.builder_destroy(&stderr_buf)

		open_ports := [?]int{80, 22, 443}
		lookup_data := Fake_Lookup_Data {
			host = make_test_host("198.51.100.42"),
			err  = .None,
		}
		probe_data := Fake_Probe_Data {
			open_ports = open_ports[:],
		}

		cancel: Cancel_Flag
		args := [?]string{
			"-target", "example.test",
			"-ports", "1-100",
			"-workers", "8",
			"-timeout", "250ms",
		}
		code := run(
			&cancel,
			args[:],
			strings.to_writer(&stdout_buf),
			strings.to_writer(&stderr_buf),
			Run_Deps {
				lookup      = fake_lookup_proc,
				lookup_data = &lookup_data,
				probe       = fake_probe_proc,
				probe_data  = &probe_data,
			},
		)
		testing.expect_value(t, code, 0)
		testing.expect_value(t, lookup_data.called, 1)
		testing.expect_value(t, probe_data.probed_count, 100)
		testing.expect_value(t, strings.to_string(stdout_buf), "Open ports on example.test (1-100): [22, 80]\n")
	}

	// Cancel before the lookup even runs: run() should notice, skip DNS entirely (the fake records
	// zero calls), and exit 130 with the resolution interruption message. This guards the promise
	// that a canceled scan never touches the network.
	@(test)
	test_run_cli_interrupted_during_lookup :: proc(t: ^testing.T) {
		stdout_buf := strings.builder_make()
		defer strings.builder_destroy(&stdout_buf)
		stderr_buf := strings.builder_make()
		defer strings.builder_destroy(&stderr_buf)

		lookup_data := Fake_Lookup_Data {
			host = make_test_host("198.51.100.42"),
			err  = .None,
		}

		cancel := Cancel_Flag{canceled = true}
		args := [?]string{"-target", "example.test", "-ports", "80"}
		code := run(
			&cancel,
			args[:],
			strings.to_writer(&stdout_buf),
			strings.to_writer(&stderr_buf),
			Run_Deps {
				lookup      = fake_lookup_proc,
				lookup_data = &lookup_data,
			},
		)
		testing.expect_value(t, code, 130)
		testing.expect_value(t, lookup_data.called, 0)
		testing.expect(
			t,
			strings.contains(strings.to_string(stderr_buf), "interrupted during host resolution"),
			"expected host resolution interruption message in stderr",
		)
	}

	// Make the fake DNS fail with Lookup_Failed and confirm run() maps that to exit code 1 and a
	// stderr message naming the error. The lookup still gets called exactly once; we are testing
	// failure handling, not skipping.
	@(test)
	test_run_cli_lookup_failure :: proc(t: ^testing.T) {
		stdout_buf := strings.builder_make()
		defer strings.builder_destroy(&stdout_buf)
		stderr_buf := strings.builder_make()
		defer strings.builder_destroy(&stderr_buf)

		lookup_data := Fake_Lookup_Data {
			err = .Lookup_Failed,
		}

		cancel: Cancel_Flag
		args := [?]string{"-target", "bad.invalid", "-ports", "80"}
		code := run(
			&cancel,
			args[:],
			strings.to_writer(&stdout_buf),
			strings.to_writer(&stderr_buf),
			Run_Deps {
				lookup      = fake_lookup_proc,
				lookup_data = &lookup_data,
			},
		)
		testing.expect_value(t, code, 1)
		testing.expect_value(t, lookup_data.called, 1)
		testing.expect(
			t,
			strings.contains(strings.to_string(stderr_buf), "Lookup_Failed"),
			"expected Lookup_Failed error message in stderr",
		)
	}
}
