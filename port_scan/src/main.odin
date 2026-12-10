// The CLI entry point for port_scan: flag parsing, signal handling, and orchestration of everything
// else. Design note for readers coming from Go: instead of keeping everything inside main(), all
// program logic lives in run(), which takes an explicit cancellation flag, argument slice, output
// writers, and optional Run_Deps hooks. Production main() wires up OS signals, stdout/stderr, and
// os.args; tests call run() directly in memory without spawning subprocesses or touching the
// network. That split is what makes the whole CLI testable.
package main

import "core:flags"
import "core:fmt"
import "core:io"
import "core:os"
import "core:sys/posix"

// ================================================================================================
// Constants and CLI Options

// Sensible defaults so the tool does something useful with zero flags: scan the local machine's
// well known ports, one second per port, a hundred workers. Scanning localhost by default is also
// a safety choice; nobody should point a scanner at a stranger's host by accident.
DEFAULT_TARGET  :: "127.0.0.1"
DEFAULT_PORTS   :: "1-1024"
DEFAULT_TIMEOUT :: "1s"
DEFAULT_WORKERS :: 100

// ------------------------------------------------------------------------------------------------
// The command line flags, parsed by Odin's core:flags package. The interesting part is those
// backtick `usage` tags: core:flags inspects the struct fields and their tags at runtime using RTTI
// (Run Time Type Information) to populate values AND format the help text printed by write_usage().
// One struct declaration gives us parsing, validation metadata, and documentation all at once.
Options :: struct {
	target:  string `usage:"Host or IP address to scan (default: 127.0.0.1)."`,
	ports:   string `usage:"Single port or inclusive range, such as 80 or 1-1024 (default: 1-1024)."`,
	timeout: string `usage:"Dial timeout per port, such as 500ms or 1s (default: 1s)."`,
	workers: int    `usage:"Number of concurrent worker threads (default: 100)."`,
}

// ================================================================================================
// Signal Handling

// The one global in this program, and deliberately so: it is the single place both the OS signal
// handler and every worker thread agree to meet. Only on_sigint() writes it; everything else reads
// it through atomic loads during a scan.
@(private="file")
sigint_cancel: Cancel_Flag

// ------------------------------------------------------------------------------------------------
// Invoked directly by the OS when the user presses Ctrl+C. Two Odin details matter here:
// 1. The `proc "c"` calling convention matches POSIX sigaction's C callback signature, which means
//    there is no Odin context parameter available inside this procedure.
// 2. Signal handlers must stay async signal safe: no heap allocations, no mutex locks, and no
//    buffered I/O. An atomic store on a single boolean is safe and visible to all worker threads,
//    so that is exactly what we do. The underscore parameter name says "a signal number arrives;
//    we do not care which one" because only SIGINT is wired up.
@(private="file")
on_sigint :: proc "c" (_: posix.Signal) {
	cancel_flag_set(&sigint_cancel)
}

// ------------------------------------------------------------------------------------------------
// Register on_sigint for SIGINT via POSIX sigaction. The empty sa_flags is intentional and worth
// explaining: omitting SA_RESTART means a blocking poll() wakes up with EINTR right away instead
// of waiting out the current poll slice, so Ctrl+C feels instant even mid-dial. A common pitfall
// is reaching for SA_RESTART out of habit; here it would make cancellation sluggish.
install_signal_handler :: proc() {
	sa: posix.sigaction_t
	sa.sa_handler = on_sigint
	posix.sigemptyset(&sa.sa_mask)
	sa.sa_flags = {}
	_ = posix.sigaction(.SIGINT, &sa, nil)
}

// ================================================================================================
// CLI Runner

// Optional procedure hooks for testing CLI flows without real DNS or sockets. Odin does not have
// Go interfaces; passing procedure pointers plus rawptr user data inside a zero defaulted struct
// achieves the same decoupling with zero vtable or heap overhead. Production leaves every field
// nil and gets the real implementations; tests fill them in with fakes.
Run_Deps :: struct {
	lookup:      Lookup_Proc,
	lookup_data: rawptr,
	probe:       Probe_Proc,
	probe_data:  rawptr,
}

// ------------------------------------------------------------------------------------------------
// Print the help text, one line of real work: core:flags generates it from the Options struct's
// usage tags (see above), so this help can never drift out of sync with the actual flags. It goes
// to stderr because that is where CLI conventions put usage on errors and -h alike.
write_usage :: proc(stderr: io.Writer) {
	flags.write_usage(stderr, Options, "port_scan", .Unix)
}

// ------------------------------------------------------------------------------------------------
// The entire program in one procedure: parse flags, validate inputs, resolve the host, scan, and
// format output. Exit codes mirror standard CLI conventions:
// * 0:   Scan finished cleanly (or -h / --help was requested)
// * 1:   Target host validation or DNS resolution failed
// * 2:   Invalid CLI flags, unexpected positional arguments, or out of range values
// * 130: Interrupted by SIGINT (or pre canceled flag), after printing any partial open ports
//
// Notice that run() takes its writers and dependencies as parameters instead of reaching for
// globals; that is what lets the test suite drive it in memory with fake DNS and probes.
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

// ------------------------------------------------------------------------------------------------
// The thin production shell around run(): install the signal handler first (so an early Ctrl+C is
// caught), wrap the OS file handles as io.Writers so run() stays stream agnostic, and hand over
// os.args. Then exit with whatever code run() returns; that is the whole trick.
main :: proc() {
	install_signal_handler()

	// Wrap os.File handles into io.Stream and then io.Writer so run() stays stream agnostic.
	stdout := io.to_writer(os.to_stream(os.stdout))
	stderr := io.to_writer(os.to_stream(os.stderr))
	args := os.args[1:] if len(os.args) > 1 else nil

	code := run(&sigint_cancel, args, stdout, stderr)
	os.exit(code)
}
