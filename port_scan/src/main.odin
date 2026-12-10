// CLI entry point, flag parsing, signal handling, and orchestration for port_scan.
//
// Design note for readers coming from Go:
// Instead of keeping everything inside main(), we put all program logic into run(), which accepts
// an explicit cancellation flag, argument slice, output writers, and optional Run_Deps hooks.
// Production main() wires up OS signals, stdout/stderr, and os.args, while tests call run()
// directly in memory without spawning subprocesses or touching the network.
package main

import "core:flags"
import "core:fmt"
import "core:io"
import "core:os"
import "core:sys/posix"

// ================================================================================================
// Constants and CLI Options

DEFAULT_TARGET  :: "127.0.0.1"
DEFAULT_PORTS   :: "1-1024"
DEFAULT_TIMEOUT :: "1s"
DEFAULT_WORKERS :: 100

// Options defines the command line flags parsed by Odin's core:flags package.
// core:flags inspects these struct fields and `usage` tags at runtime using RTTI (Run Time Type
// Information) to populate values and format the help text printed by write_usage().
Options :: struct {
	target:  string `usage:"Host or IP address to scan (default: 127.0.0.1)."`,
	ports:   string `usage:"Single port or inclusive range, such as 80 or 1-1024 (default: 1-1024)."`,
	timeout: string `usage:"Dial timeout per port, such as 500ms or 1s (default: 1s)."`,
	workers: int    `usage:"Number of concurrent worker threads (default: 100)."`,
}

// ================================================================================================
// Signal Handling

// Global signal flag updated only by on_sigint() and read via atomic loads during a scan.
@(private="file")
sigint_cancel: Cancel_Flag

// on_sigint is invoked directly by the OS when the user presses Ctrl+C.
//
// Two Odin details matter here:
// 1. Calling convention `proc "c"` matches POSIX sigaction's C callback signature, meaning there is
//    no Odin context parameter available inside this procedure.
// 2. Signal handlers must stay async signal safe: no heap allocations, no mutex locks, and no
//    buffered I/O. An atomic store on a single boolean is safe and visible to all worker threads.
@(private="file")
on_sigint :: proc "c" (_: posix.Signal) {
	cancel_flag_set(&sigint_cancel)
}

// install_signal_handler registers on_sigint for SIGINT.
// Leaving sa_flags empty omits SA_RESTART intentionally so a blocking poll() wakes up with EINTR
// right away instead of waiting out the current poll slice.
install_signal_handler :: proc() {
	sa: posix.sigaction_t
	sa.sa_handler = on_sigint
	posix.sigemptyset(&sa.sa_mask)
	sa.sa_flags = {}
	_ = posix.sigaction(.SIGINT, &sa, nil)
}

// ================================================================================================
// CLI Runner

// Run_Deps holds optional procedure hooks for testing CLI flows without real DNS or sockets.
// Odin does not have Go interfaces; passing procedure pointers + rawptr user data inside a
// zero defaulted struct achieves the same decoupling with zero vtable or heap overhead.
Run_Deps :: struct {
	lookup:      Lookup_Proc,
	lookup_data: rawptr,
	probe:       Probe_Proc,
	probe_data:  rawptr,
}

// write_usage prints formatted CLI help to stderr using core:flags RTTI metadata.
write_usage :: proc(stderr: io.Writer) {
	flags.write_usage(stderr, Options, "port_scan", .Unix)
}

// run executes flag parsing, validation, host resolution, scanning, and output formatting.
//
// Exit codes mirror standard CLI conventions:
// * 0:   Scan finished cleanly (or -h / --help was requested)
// * 1:   Target host validation or DNS resolution failed
// * 2:   Invalid CLI flags, unexpected positional arguments, or out of range values
// * 130: Interrupted by SIGINT (or pre canceled flag), after printing any partial open ports
run :: proc(
	cancel: ^Cancel_Flag,
	args:   []string,
	stdout: io.Writer,
	stderr: io.Writer,
	deps := Run_Deps{},
) -> int {
	// Seed defaults before parsing so omitted flags keep their expected values.
	opts := Options {
		target  = DEFAULT_TARGET,
		ports   = DEFAULT_PORTS,
		timeout = DEFAULT_TIMEOUT,
		workers = DEFAULT_WORKERS,
	}

	// Parse in .Unix style so -target, --target, and --target=value all work.
	// Note that core:flags rejects empty option strings (such as -target "") as a Parse_Error.
	if parse_err := flags.parse(&opts, args, .Unix); parse_err != nil {
		switch err in parse_err {
		case flags.Help_Request:
			write_usage(stderr)
			return 0
		case flags.Parse_Error:
			fmt.wprintfln(stderr, "error: %s", err.message)
			write_usage(stderr)
			return 2
		case flags.Validation_Error:
			fmt.wprintfln(stderr, "error: %s", err.message)
			write_usage(stderr)
			return 2
		case flags.Open_File_Error:
			fmt.wprintfln(stderr, "error: failed to open file %q", err.filename)
			write_usage(stderr)
			return 2
		}
	}

	if opts.workers < 1 {
		fmt.wprintln(stderr, "error: -workers must be >= 1")
		return 2
	}

	timeout, dur_err := parse_duration(opts.timeout)
	if dur_err != .None {
		fmt.wprintfln(stderr, "error: invalid -timeout %q (%v)", opts.timeout, dur_err)
		return 2
	}
	if timeout <= 0 {
		fmt.wprintln(stderr, "error: -timeout must be > 0")
		return 2
	}

	port_range, pr_err := parse_port_range(opts.ports)
	if pr_err != .None {
		fmt.wprintfln(stderr, "error: invalid -ports %q (%v)", opts.ports, pr_err)
		write_usage(stderr)
		return 2
	}

	host, res_err := resolve_host(cancel, opts.target, deps.lookup, deps.lookup_data)
	if res_err != .None {
		if res_err == .Canceled || is_canceled(cancel) {
			fmt.wprintln(stderr, "interrupted during host resolution")
			return 130
		}
		fmt.wprintfln(stderr, "error: resolve %q failed (%v)", opts.target, res_err)
		return 1
	}

	// scan() allocates the returned dynamic array using context.allocator; defer frees it on exit.
	open_ports := scan(cancel, Scan_Config {
		host       = host,
		ports      = port_range,
		workers    = opts.workers,
		timeout    = timeout,
		probe      = deps.probe,
		probe_data = deps.probe_data,
	})
	defer delete(open_ports)

	exit_code := 0
	if is_canceled(cancel) {
		fmt.wprintln(stderr, "interrupted; partial results")
		exit_code = 130
	}

	// Format the port range into a small stack buffer so printing never allocates on the heap.
	range_buf: [32]u8
	range_str := port_range_format(port_range, range_buf[:])
	fmt.wprintfln(stdout, "Open ports on %s (%s): %v", opts.target, range_str, open_ports[:])
	return exit_code
}

// main wires OS level signals, standard streams, and command line arguments into run().
main :: proc() {
	install_signal_handler()

	// Wrap os.File handles into io.Stream and then io.Writer so run() stays stream agnostic.
	stdout := io.to_writer(os.to_stream(os.stdout))
	stderr := io.to_writer(os.to_stream(os.stderr))
	args := os.args[1:] if len(os.args) > 1 else nil

	code := run(&sigint_cancel, args, stdout, stderr)
	os.exit(code)
}
