// End to end and validation tests for the CLI runner (run()).
//
// Odin testing idioms shown here:
// * `strings.builder_make()` + `defer strings.builder_destroy()` captures stdout and stderr in memory
//   via `strings.to_writer()` with zero leaks under `ODIN_TEST_FAIL_ON_BAD_MEMORY=true`.
// * Real loopback socket tests verify full argument parsing, local scanning, and output formatting.
// * `Run_Deps` tests inject Fake_Lookup_Data and Fake_Probe_Data to test DNS failure, host
//   resolution cancellation, and sorted CLI output deterministically without touching the network.
package main

import "core:fmt"
import "core:net"
import "core:strings"
import "core:testing"

// ================================================================================================
// CLI Runner Tests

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

when ODIN_TEST {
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
