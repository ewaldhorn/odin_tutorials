// The heart of the scanner: concurrent TCP connect probing, non blocking socket timeouts, and
// cooperative cancellation, all in one file. Architecture overview:
// * Cancel_Flag is a lock free on/off switch shared between the POSIX SIGINT handler and every
//   worker thread, so Ctrl+C can stop the whole scan without any mutexes in the hot path.
// * dial_tcp_timeout implements per port connect timeouts with POSIX O_NONBLOCK + connect() +
//   poll() + getsockopt(SO_ERROR), sliced into POLL_SLICE_MS intervals so a signal wakes us fast.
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

// Each poll() wait is capped at 50 milliseconds. Why not just sleep for the whole timeout? Because
// a signal (Ctrl+C) can only interrupt poll() between slices, and capping the slice keeps active
// dials responsive to cancellation without busy looping.
POLL_SLICE_MS :: 50

// ------------------------------------------------------------------------------------------------
// The shared on/off switch for cancellation. One bool, written atomically by the signal handler
// and read atomically by every worker thread. Cooperative means threads check it themselves at
// safe points; nobody gets yanked mid-syscall, which keeps everything predictable.
Cancel_Flag :: struct {
	canceled: bool,
}

// ------------------------------------------------------------------------------------------------
// The shape of a "is this port open?" function, as a type so it can be passed around like any
// other value. Same trick as Lookup_Proc in resolver.odin: production passes nil and gets the real
// dial_tcp_timeout, while tests inject a fake that answers instantly without touching sockets.
Probe_Proc :: #type proc(
	host:      Resolved_Host,
	port:      int,
	timeout:   time.Duration,
	cancel:    ^Cancel_Flag,
	user_data: rawptr,
) -> bool

// ------------------------------------------------------------------------------------------------
// Everything a scan needs, bundled into one value the caller fills in: which host (already
// resolved), which port range, how many workers, and the per port timeout. The probe fields are
// optional injection points; nil means "use the defaults".
Scan_Config :: struct {
	host:       Resolved_Host,
	ports:      Port_Range,
	workers:    int,
	timeout:    time.Duration,
	probe:      Probe_Proc,
	probe_data: rawptr,
}

// ------------------------------------------------------------------------------------------------
// The shared scratch space all workers pull from: the atomic next-port counter, a mutex guarding
// the results slice, and copies of everything a probe needs. It lives on scan()'s stack, not the
// heap, which is safe only because scan() joins every worker thread before returning; nothing can
// still be touching this memory by then. No allocation, no reference counting, no cleanup.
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

// ------------------------------------------------------------------------------------------------
// Flip the cancellation switch with an atomic store, so every thread sees the change without a
// lock. The "contextless" attribute is doing real work here: Odin's context (allocators and such)
// is thread local magic that a C calling convention signal handler cannot rely on, so this proc
// promises not to touch it. That is what makes it safe to call from the SIGINT handler.
cancel_flag_set :: proc "contextless" (flag: ^Cancel_Flag) {
	if flag != nil {
		sync.atomic_store(&flag.canceled, true)
	}
}

// The read side of the switch, also contextless for the same reason as above. A nil flag simply
// means "nobody is tracking cancellation here", which reads as not canceled.
is_canceled :: proc "contextless" (flag: ^Cancel_Flag) -> bool {
	return flag != nil && sync.atomic_load(&flag.canceled)
}

// ================================================================================================
// Non Blocking TCP Dialing

// Try to connect to host:port within timeout; true means the port is open. This is the most
// involved proc in the project, so here is the plan: create a socket, flip it to non blocking mode
// with fcntl, call connect() (which returns EINPROGRESS immediately), then poll() for writability
// while checking our deadline and the cancel flag between short slices. When poll says writable we
// ask getsockopt(SO_ERROR) whether the connection actually succeeded or was refused.
//
// Why POSIX instead of core:net.dial_tcp? Because dial_tcp performs a blocking connect(), which
// waits for the OS SYN retry timeout (often 75+ seconds!) on filtered ports. Non blocking mode is
// what lets us enforce any sub second timeout and stay responsive to Ctrl+C at all times.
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

// The worker loop: keep grabbing ports until the counter runs past the end, then go home. Each
// grab is one sync.atomic_add, and here is the cute part: atomic_add returns the value *before*
// adding 1, so initializing next_port to cfg.ports.start hands out every port in [start, end]
// exactly once, with zero lock contention and no work queue in sight. Open ports get appended
// under a mutex, which is the only lock in the whole hot path.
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

// ------------------------------------------------------------------------------------------------
// The thin shim thread.create wants: it receives the thread handle, digs our Scan_State back out
// of t.data (we stashed it there at spawn time), and runs the worker loop. Odin threads cannot
// take arguments directly, so this little adapter is how data gets across.
@(private="file")
worker_thread_proc :: proc(t: ^thread.Thread) {
	state := (^Scan_State)(t.data)
	run_worker(state)
}

// ------------------------------------------------------------------------------------------------
// Run the whole scan: set up shared state, spin up workers (or skip straight to work if there is
// only one), join everything, sort the results, and hand back a dynamic array of open ports in
// ascending order. The caller owns that array and should delete() it when done. Two small
// optimizations hide below: a single worker runs on the calling thread with no spawn overhead at
// all, and if the OS refuses every thread.create we fall back to scanning serially instead of
// failing outright.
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
