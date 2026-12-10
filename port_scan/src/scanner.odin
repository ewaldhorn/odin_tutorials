// Concurrent TCP connect port scanner, non blocking socket timeout dialing, and cancellation.
//
// Architecture overview:
// * Cancel_Flag provides lock free cooperative cancellation shared between the POSIX SIGINT
//   handler and all worker threads.
// * dial_tcp_timeout implements per port connect timeouts via POSIX O_NONBLOCK + connect() +
//   poll() + getsockopt(SO_ERROR), sliced into POLL_SLICE_MS intervals so Ctrl+C wakes quickly.
// * scan() launches up to `workers` OS threads that pull port numbers from a single atomic
//   counter (sync.atomic_add) instead of Go channels, then sorts and returns any open ports.
package main

import "core:c"
import "core:slice"
import "core:sync"
import "core:sys/posix"
import "core:thread"
import "core:time"

// ================================================================================================
// Constants and Types

// Cap each poll() slice at 50ms so SIGINT cancellation stops active dials promptly.
POLL_SLICE_MS :: 50

// Cancel_Flag coordinates cooperative cancellation across threads and the SIGINT handler.
Cancel_Flag :: struct {
	canceled: bool,
}

// Probe_Proc defines an injectable TCP port probe procedure.
// Production code defaults to dial_tcp_timeout; tests can swap in a deterministic fake.
Probe_Proc :: #type proc(
	host:      Resolved_Host,
	port:      int,
	timeout:   time.Duration,
	cancel:    ^Cancel_Flag,
	user_data: rawptr,
) -> bool

// Scan_Config configures a concurrent TCP connect scan against a resolved host.
Scan_Config :: struct {
	host:       Resolved_Host,
	ports:      Port_Range,
	workers:    int,
	timeout:    time.Duration,
	probe:      Probe_Proc,
	probe_data: rawptr,
}

// Scan_State holds the shared work counter and protected output slice for worker threads.
// Because scan() joins every worker thread before returning, Scan_State can live safely on scan()'s
// stack without heap allocation or reference counting.
@(private="file")
Scan_State :: struct {
	host:          Resolved_Host,
	end_port:      int,
	timeout:       time.Duration,
	cancel:        ^Cancel_Flag,
	probe:         Probe_Proc,
	probe_data:    rawptr,
	next_port:     int,
	results_mutex: sync.Mutex,
	open_ports:    [dynamic]int,
}

// ================================================================================================
// Cancellation Helpers

// cancel_flag_set marks the flag canceled using an atomic store so signal handlers and threads see it.
// Marked "contextless" so it can be called safely from the C calling convention SIGINT handler.
cancel_flag_set :: proc "contextless" (flag: ^Cancel_Flag) {
	if flag != nil {
		sync.atomic_store(&flag.canceled, true)
	}
}

// is_canceled returns true when flag is non nil and has been marked canceled.
is_canceled :: proc "contextless" (flag: ^Cancel_Flag) -> bool {
	return flag != nil && sync.atomic_load(&flag.canceled)
}

// ================================================================================================
// Non Blocking TCP Dialing

// dial_tcp_timeout attempts a TCP connection to host:port within timeout, returning true if open.
//
// Why POSIX instead of core:net.dial_tcp?
// Odin's core:net.dial_tcp performs a blocking connect(), which waits for the OS SYN retry timeout
// (often 75+ seconds) on filtered ports. Putting the socket into non blocking mode lets poll()
// enforce any sub second timeout and check Cancel_Flag between short POLL_SLICE_MS slices.
dial_tcp_timeout :: proc(
	host:    Resolved_Host,
	port:    int,
	timeout: time.Duration,
	cancel:  ^Cancel_Flag,
	_:       rawptr = nil,
) -> bool {
	if is_canceled(cancel) || timeout <= 0 {
		return false
	}

	fd := posix.socket(host.family, .STREAM, .TCP)
	if fd < 0 {
		return false
	}
	defer posix.close(fd)

	// Switch the socket to non blocking mode so connect() returns immediately with EINPROGRESS.
	raw_flags := posix.fcntl(fd, .GETFL, 0)
	if raw_flags < 0 {
		return false
	}
	o_flags := transmute(posix.O_Flags)raw_flags
	if posix.fcntl(fd, .SETFL, o_flags + {.NONBLOCK}) < 0 {
		return false
	}

	// Copy the resolved sockaddr and patch only the destination port.
	// Casting to u16be handles host to network byte order (big endian) automatically in Odin.
	addr := host.addr
	#partial switch host.family {
	case .INET:
		sin := (^posix.sockaddr_in)(&addr)
		sin.sin_port = u16be(port)
	case .INET6:
		sin6 := (^posix.sockaddr_in6)(&addr)
		sin6.sin6_port = u16be(port)
	case:
		return false
	}

	// Loopback connections can succeed synchronously even on non blocking sockets.
	if posix.connect(fd, (^posix.sockaddr)(&addr), host.addr_len) == .OK {
		return true
	}

	err := posix.errno()
	if err != .EINPROGRESS && err != .EWOULDBLOCK {
		return false
	}

	// Poll against a monotonic tick deadline until writable, refused, timed out, or canceled.
	deadline := time.tick_add(time.tick_now(), timeout)
	for {
		if is_canceled(cancel) {
			return false
		}

		remaining := time.tick_diff(time.tick_now(), deadline)
		if remaining <= 0 {
			return false
		}

		wait_ms := int(time.duration_milliseconds(remaining))
		if wait_ms <= 0 {
			wait_ms = 1
		}
		wait_ms = min(wait_ms, POLL_SLICE_MS)

		// A non blocking connect() signals completion (both success and failure) by becoming
		// writable (POLLOUT). We then inspect SO_ERROR to distinguish open from refused/timed out.
		pfd := posix.pollfd {
			fd     = fd,
			events = {.OUT},
		}
		ready := posix.poll(&pfd, 1, c.int(wait_ms))
		if ready == 0 {
			continue
		}
		if ready < 0 {
			if posix.errno() == .EINTR {
				continue
			}
			return false
		}

		if .NVAL in pfd.revents || .ERR in pfd.revents {
			return false
		}

		so_err: c.int = 0
		so_err_len := posix.socklen_t(size_of(so_err))
		if posix.getsockopt(fd, posix.SOL_SOCKET, .ERROR, &so_err, &so_err_len) != .OK {
			return false
		}
		return so_err == 0
	}
}

// ================================================================================================
// Worker Pool

// run_worker drains ports atomically from state and appends open ports under a mutex.
// sync.atomic_add returns the value *before* adding 1, so initializing next_port = cfg.ports.start
// hands out every port in [start, end] exactly once with zero lock contention.
@(private="file")
run_worker :: proc(state: ^Scan_State) {
	for {
		if is_canceled(state.cancel) {
			return
		}

		port := sync.atomic_add(&state.next_port, 1)
		if port > state.end_port {
			return
		}

		if state.probe(state.host, port, state.timeout, state.cancel, state.probe_data) {
			sync.mutex_lock(&state.results_mutex)
			append(&state.open_ports, port)
			sync.mutex_unlock(&state.results_mutex)
		}
	}
}

@(private="file")
worker_thread_proc :: proc(t: ^thread.Thread) {
	state := (^Scan_State)(t.data)
	run_worker(state)
}

// scan probes the configured TCP port range on cfg.host and returns sorted open port numbers.
// The caller owns the returned dynamic array and should delete() it when done.
scan :: proc(cancel: ^Cancel_Flag, cfg: Scan_Config, allocator := context.allocator) -> [dynamic]int {
	context.allocator = allocator
	total_ports := port_range_len(cfg.ports)
	if total_ports == 0 || is_canceled(cancel) {
		return make([dynamic]int, 0, 0, allocator)
	}

	probe_fn := cfg.probe
	if probe_fn == nil {
		probe_fn = dial_tcp_timeout
	}
	state := Scan_State {
		host       = cfg.host,
		end_port   = cfg.ports.end,
		timeout    = cfg.timeout,
		cancel     = cancel,
		probe      = probe_fn,
		probe_data = cfg.probe_data,
		next_port  = cfg.ports.start,
		open_ports = make([dynamic]int, 0, allocator),
	}

	num_workers := min(max(cfg.workers, 1), total_ports)
	// Single port or single worker scans run directly on the calling thread to skip spawn overhead.
	if num_workers == 1 {
		run_worker(&state)
		slice.sort(state.open_ports[:])
		return state.open_ports
	}

	threads := make([dynamic]^thread.Thread, 0, num_workers, allocator)
	defer {
		for t in threads {
			thread.join(t)
			thread.destroy(t)
		}
		delete(threads)
	}

	for _ in 0 ..< num_workers {
		t := thread.create(worker_thread_proc)
		if t == nil {
			continue
		}
		t.data = &state
		append(&threads, t)
		thread.start(t)
	}

	// Fall back to the calling thread if the OS refused all worker thread spawns.
	if len(threads) == 0 {
		run_worker(&state)
	} else {
		for t in threads {
			thread.join(t)
			thread.destroy(t)
		}
		clear(&threads)
	}

	slice.sort(state.open_ports[:])
	return state.open_ports
}
