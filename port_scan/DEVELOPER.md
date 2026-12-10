# Developer Tutorial: Building a Concurrent Port Scanner in Idiomatic Odin

This guide walks through how `port_scan` is put together from an empty directory to a tested, multi threaded POSIX CLI binary.

It assumes you already know basic Odin syntax (procedures, structs, enums, slices, `defer`, and `odin build`), and focuses on the parts that feel different once you move past single threaded tutorials:

* Designing pure, zero allocation data modules first
* Talking directly to POSIX sockets (`O_NONBLOCK`, `connect`, `poll`, `SO_ERROR`) and DNS (`getaddrinfo`)
* Managing OS threads with `core:thread` and lock free work counters with `core:sync`
* Writing async signal safe `SIGINT` handlers with `proc "c"` and `"contextless"`
* Structuring dependency injection without interfaces (`Lookup_Proc`, `Probe_Proc`, `Run_Deps`)
* Writing fast, leak checked tests with `core:testing`, `when ODIN_TEST`, and `@require import`

We build from the inside out:

1. Project scaffold and scripts
2. Pure value modules (`port_range.odin`, `duration.odin`)
3. Host validation and POSIX DNS (`resolver.odin`)
4. Non blocking TCP dialer and cancellation (`scanner.odin`, Part 1)
5. Worker thread pool (`scanner.odin`, Part 2)
6. Signal handling, `core:flags`, and decoupling `main()` from `run()` (`main.odin`)
7. Idiomatic Odin testing (`*_test.odin`)
8. Verification and next challenges

---

## Step 1: Project Layout and Scripts

Every `.odin` file in `src/` declares `package main`. For a focused CLI tool, keeping one flat package avoids import cycles and cross package visibility friction while still splitting code cleanly by topic.

```text
port_scan/
├── ols.json               # Language server config pointing at src/
├── build.sh               # Builds dist/port_scan with -vet
├── run.sh                 # Builds and runs dist/port_scan "$@"
├── test.sh                # Runs odin test src with strict leak failures
├── README.md              # User guide and architecture reference
├── DEVELOPER.md           # This step by step developer walkthrough
└── src/
    ├── port_range.odin
    ├── port_range_test.odin
    ├── duration.odin
    ├── resolver.odin
    ├── scanner.odin
    ├── scanner_test.odin
    ├── main.odin
    └── main_test.odin
```

Two script habits are worth adopting in every native Odin project:

1. **Always compile with `-vet`** in [build.sh](build.sh):

   ```bash
   mkdir -p dist
   odin build src -vet -o:speed -out:dist/port_scan
   ```

   `-vet` catches unused variables, unused imports, shadowing, and style slips early.

2. **Turn leak warnings into test failures** in [test.sh](test.sh):

   ```bash
   odin test src -vet -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true "$@"
   ```

   By default, `odin test` enables a tracking allocator and *logs* memory leaks, yet still exits with status `0`. Setting `ODIN_TEST_FAIL_ON_BAD_MEMORY=true` makes any leaked slice, dynamic array, or unjoined thread fail the test run immediately.

[ols.json](ols.json) simply tells the Odin Language Server to typecheck `src/` using your host OS target (unlike WebAssembly projects that pass `-target:js_wasm32`).

---

## Step 2: Pure Value Modules First (`port_range.odin` and `duration.odin`)

Before touching sockets or threads, build the modules that have zero OS dependencies. Pure value modules are trivial to test and teach two foundational Odin habits: **enum errors** and **caller owned buffers**.

### Inclusive Port Ranges ([src/port_range.odin](src/port_range.odin))

Instead of allocating error strings on the heap (`fmt.Errorf(...)` in Go), `parse_port_range` returns a plain enum:

```odin
Port_Range :: struct {
	start: int,
	end:   int,
}

Port_Range_Error :: enum {
	None,
	Invalid_Start,
	Invalid_End,
	Out_Of_Bounds,
}
```

And when formatting a `Port_Range` for printing, `port_range_format` writes into a `[]u8` slice provided by the caller using `fmt.bprintf`:

```odin
port_range_format :: proc(r: Port_Range, buf: []u8) -> string {
	if r.start == r.end {
		return fmt.bprintf(buf, "%d", r.start)
	}
	return fmt.bprintf(buf, "%d-%d", r.start, r.end)
}
```

Why pass `buf: []u8` instead of returning a `strings.clone` or `fmt.aprintf` string? Because the caller already has a stack `[32]u8` buffer right before printing, so formatting uses zero heap memory and needs no `delete()`.

Notice also how `parse_decimal_port` checks every byte against `'0'..'9'` before calling `strconv.parse_int(s, 10)`. That single check rejects leading signs (`"-80"`), whitespace, and extra dashes (`"1-2-3"`) cleanly.

### Duration Parsing ([src/duration.odin](src/duration.odin))

Odin's `core:time.Duration` is a `distinct i64` storing nanoseconds. `core:time` does not ship a string parser for compound CLI syntax like `"500ms"` or `"1m30s"`, so `parse_duration` parses `[+|-](0 | (<int>[.<frac>]<unit>)+)` directly.

Two details make it rock solid:

* **Use `i128` for intermediate math:** Checking whether `int_part * unit_nanos + frac_nanos` overflows a signed 64 bit integer is clean and exact in `i128`, including handling two's complement `min(i64)` magnitude (`max(i64) + 1`) when `neg` is true.
* **Cap fractional scaling:** Once `frac_scale > 1_000_000_000_000`, extra digits past nanosecond precision are skipped instead of overflowing `frac_part` or `frac_scale`.

### First Tests ([src/port_range_test.odin](src/port_range_test.odin))

Any procedure tagged `@(test)` with signature `proc(t: ^testing.T)` is picked up automatically by `odin test src`. Table driven tests use a local `Case` struct and a stack array `[?]Case`:

```odin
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
		// ...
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
```

---

## Step 3: Host Validation, POSIX DNS, and `Lookup_Proc` ([src/resolver.odin](src/resolver.odin))

`resolve_host()` converts a user supplied `-target` string into a ready to connect `posix.sockaddr_storage` without leaking memory.

### Inline Buffer Structs and the Slice Lifetime Gotcha

Look closely at `Resolved_Host` and `resolved_host_ip`:

```odin
Resolved_Host :: struct {
	family:   posix.AF,
	addr:     posix.sockaddr_storage,
	addr_len: posix.socklen_t,
	ip_buf:   [128]u8,
	ip_len:   int,
}

resolved_host_ip :: proc(h: ^Resolved_Host) -> string {
	return string(h.ip_buf[:h.ip_len])
}
```

Storing `ip_buf: [128]u8` inline inside the struct keeps `Resolved_Host` a pure value type with no destructor.

> **Important Odin gotcha:** Why does `resolved_host_ip` take a pointer `h: ^Resolved_Host` instead of `h: Resolved_Host`?
> In Odin, value parameters are copied onto the procedure's stack frame. If `resolved_host_ip` took `h: Resolved_Host` by value and returned `string(h.ip_buf[:h.ip_len])`, the returned string would point into the callee's stack copy, which becomes dangling memory the moment `resolved_host_ip` returns! Taking `^Resolved_Host` ensures the slice points into the caller's struct.

### Stack First Helpers (`strings.builder_from_bytes` and `to_cstring_with_buf`)

Two small helpers keep normal inputs free of heap allocations:

* `format_ip_into_buf` creates a `strings.Builder` backed by `host.ip_buf[:]` via `strings.builder_from_bytes(dst)`, then passes it to `net.address_to_string(addr, &b)`. Zero allocations.
* `to_cstring_with_buf` copies short strings (hostnames under 256 bytes, IPv6 zone names under 64 bytes) into a stack buffer with a trailing `0` byte, falling back to `strings.clone_to_cstring(..., context.temp_allocator)` (paired with `defer delete(...)`) only when a name exceeds the stack buffer.

### Validation Order and Cross POSIX Quirks

1. **Reject ports before IPv4 parsing:** `core:net.parse_ip4_address` accepts `"127.0.0.1:80"` internally and drops `:80`. Running bracket unwrapping and single colon rejection (`colon_count == 1`) first guarantees `127.0.0.1:80`, `:80`, and `[::1]:80` fail with `.Host_Has_Port`.
2. **IPv6 `%zone` scopes:** Targets like `fe80::1%en0` split on `'%'` and translate the interface name via `posix.if_nametoindex(c_zone)`.
3. **Darwin/BSD vs Linux `sockaddr` fields:** BSD and macOS `sockaddr_in` / `sockaddr_in6` structs carry a leading `sin_len` / `sin6_len` field that does not exist on Linux. Guarding those assignments with `when ODIN_OS != .Linux { ... }` keeps the code portable across POSIX targets.

### Making DNS Injectable with `Lookup_Proc`

Because Odin has no `interface` keyword, we decouple DNS lookups with a procedure pointer and an opaque `rawptr`:

```odin
Lookup_Proc :: #type proc(
	cancel:    ^Cancel_Flag,
	hostname:  string,
	user_data: rawptr,
) -> (host: Resolved_Host, err: Resolve_Error)
```

`resolve_host` takes optional defaulted parameters `lookup: Lookup_Proc = nil, lookup_data: rawptr = nil`. On the DNS slow path, it checks `is_canceled(cancel)` first, then calls `lookup` if provided or falls back to `posix_lookup_host` (which calls `posix.getaddrinfo`, copies the first `.INET`/`.INET6` `sockaddr`, frees the list with `defer posix.freeaddrinfo(res)`, and formats the numeric IP with `posix.getnameinfo`).

---

## Step 4: Cooperative Cancellation and Non Blocking TCP Dials ([src/scanner.odin](src/scanner.odin), Part 1)

### Why Not `core:net.dial_tcp`?

Odin's `core:net.dial_tcp` calls blocking `posix.connect()`. Against a firewalled host that drops SYN packets, a blocking `connect()` stalls for the kernel's TCP retry timeout (often 75 seconds or more), completely ignoring `-timeout 500ms` and making `Ctrl+C` feel frozen.

### `Cancel_Flag` and `"contextless"`

```odin
Cancel_Flag :: struct {
	canceled: bool,
}

cancel_flag_set :: proc "contextless" (flag: ^Cancel_Flag) {
	if flag != nil {
		sync.atomic_store(&flag.canceled, true)
	}
}

is_canceled :: proc "contextless" (flag: ^Cancel_Flag) -> bool {
	return flag != nil && sync.atomic_load(&flag.canceled)
}
```

Every normal Odin procedure receives an implicit `context` parameter (holding `allocator`, `temp_allocator`, `logger`, and `user_ptr`). C callbacks such as POSIX signal handlers (`proc "c"`) do **not** have an Odin `context`, so they cannot call default `"odin"` procedures. Marking `cancel_flag_set` and `is_canceled` as `"contextless"` lets both normal Odin threads and the `SIGINT` C handler call them safely, while `sync.atomic_store` / `sync.atomic_load` guarantee visibility across CPU cores.

### Anatomy of `dial_tcp_timeout`

Each probe runs these steps in order:

1. **Create and guard the socket:** `fd := posix.socket(host.family, .STREAM, .TCP)` followed immediately by `defer posix.close(fd)`. With `defer`, every early `return false` closes the file descriptor automatically.
2. **Enable `O_NONBLOCK`:** Read flags with `posix.fcntl(fd, .GETFL, 0)`, transmute to `posix.O_Flags`, add `{.NONBLOCK}`, and write back with `.SETFL`.
3. **Set the port in network byte order:** Copy `host.addr` to a local `addr`, cast `&addr` to `^posix.sockaddr_in` (or `sockaddr_in6`), and assign `u16be(port)`. Odin's big endian `u16be` type handles byte swapping automatically on little endian CPUs.
4. **Start the connection:** `posix.connect()` returns `.OK` immediately on fast loopback accepts, or fails with `EINPROGRESS` / `EWOULDBLOCK` while the SYN handshake proceeds in the background. Any other `errno` means the port is unreachable or refused right away.
5. **Poll in short slices (`POLL_SLICE_MS :: 50`):** Compute `deadline := time.tick_add(time.tick_now(), timeout)` using Odin's monotonic clock, and loop calling `posix.poll(&pfd, 1, c.int(wait_ms))` with `events = {.OUT}`. Capping each wait at `50ms` ensures a long `-timeout 10s` still aborts within `50ms` of `Ctrl+C`.
6. **Handle `EINTR` and inspect `SO_ERROR`:** If `poll` returns `< 0` with `EINTR`, loop around and recheck `is_canceled(cancel)`. When `poll` signals readiness (without `.NVAL` or `.ERR` in `revents`), query `posix.getsockopt(fd, posix.SOL_SOCKET, .ERROR, &so_err, &so_err_len)`. On POSIX, a non blocking `connect()` signals both success *and* failure by making the socket writable (`POLLOUT`); `so_err == 0` is what proves the port actually opened.

Just like `Lookup_Proc`, `dial_tcp_timeout` accepts `_: rawptr = nil` so it satisfies `Probe_Proc` directly when `Scan_Config.probe` is `nil`.

---

## Step 5: Concurrency Without Goroutines ([src/scanner.odin](src/scanner.odin), Part 2)

In Go, a port scanner typically uses a producer goroutine, a buffered `ports` channel, a `results` channel, and a `sync.WaitGroup`. In Odin, you work directly with OS threads (`core:thread`) and atomics (`core:sync`).

### Stack Owned `Scan_State` + Atomic Work Stealing

```odin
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
```

Notice two idiomatic patterns inside `scan()`:

* **Lock free port distribution:** `next_port` starts at `cfg.ports.start`. Each worker runs:
  ```odin
  port := sync.atomic_add(&state.next_port, 1)
  if port > state.end_port {
      return
  }
  ```
  In Odin, `sync.atomic_add` returns the **previous** value before adding `1`. Every port from `start` through `end` is claimed once across all threads with no channels, no locks, and no producer thread to shut down on cancellation.
* **Safe stack lifetime:** `state` is a local variable on `scan()`'s stack, and each worker receives `t.data = &state`. That is completely memory safe because `scan()` calls `thread.join(t)` and `thread.destroy(t)` on every thread (even via a defensive `defer` block) *before* `scan()` returns.
* **Thread lifecycle and `temp_allocator`:** Calling `thread.create(worker_thread_proc)` allocates a `^thread.Thread` with `context.allocator`, so you must pair `thread.join(t)` with `thread.destroy(t)` to avoid leaks. By default, Odin automatically gives each spawned thread its own temporary allocator and cleans it up when the thread exits.
* **Fast paths and fallbacks:** When `num_workers == 1`, `scan()` skips spawning any thread and runs `run_worker(&state)` inline. If the OS refuses all `thread.create()` calls (`len(threads) == 0`), it falls back to running on the calling thread.
* **Caller controlled allocator:** `scan()` accepts `allocator := context.allocator` and returns an owned `[dynamic]int` sorted with `slice.sort(state.open_ports[:])`.

---

## Step 6: Signals, `core:flags`, and Decoupling `main()` from `run()` ([src/main.odin](src/main.odin))

### Declarative Flags with `core:flags`

`Options` defines all CLI flags in one struct with `usage` tags:

```odin
Options :: struct {
	target:  string `usage:"Host or IP address to scan (default: scanme.nmap.org)."`,
	ports:   string `usage:"Single port or inclusive range, such as 80 or 1-1024 (default: 1-1024)."`,
	timeout: string `usage:"Dial timeout per port, such as 500ms or 1s (default: 1s)."`,
	workers: int    `usage:"Number of concurrent worker threads (default: 100)."`,
}
```

`flags.parse(&opts, args, .Unix)` uses Odin's RTTI to populate `opts`, handle `-h` / `--help` (`flags.Help_Request`), and reject unknown flags or extra positional arguments. Note one quirk of Odin's standard library: `core:flags` explicitly forbids empty flag strings (`-target ""`) as a `Parse_Error` (exit code `2`), whereas whitespace (`-target "   "`) reaches `resolve_host()` and fails with exit code `1`.

### Signal Handling Without `SA_RESTART`

```odin
@(private="file")
on_sigint :: proc "c" (_: posix.Signal) {
	cancel_flag_set(&sigint_cancel)
}

install_signal_handler :: proc() {
	sa: posix.sigaction_t
	sa.sa_handler = on_sigint
	posix.sigemptyset(&sa.sa_mask)
	sa.sa_flags = {}
	_ = posix.sigaction(.SIGINT, &sa, nil)
}
```

Leaving `sa.sa_flags = {}` (instead of setting `SA_RESTART`) is intentional: when `Ctrl+C` arrives during a blocking `posix.poll()`, the kernel interrupts `poll()` with `EINTR`, letting workers observe `is_canceled(cancel)` immediately.

### Keeping `main()` Thin

`main()` only installs the signal handler, wraps `os.stdout` and `os.stderr` into `io.Writer` values using `io.to_writer(os.to_stream(...))`, and exits with `os.exit(run(&sigint_cancel, args, stdout, stderr))`.

Everything testable lives in `run(cancel, args, stdout, stderr, deps := Run_Deps{})`, where `Run_Deps` bundles optional `Lookup_Proc` and `Probe_Proc` hooks so CLI tests can run completely in memory.

---

## Step 7: Idiomatic Odin Testing ([src/scanner_test.odin](src/scanner_test.odin) and [src/main_test.odin](src/main_test.odin))

Because Odin compiles test procedures inside the same package (`package main`), two compiler behaviors shape how you write clean tests:

### 1. Gate Test Doubles with `when ODIN_TEST` (and Wrap the `@(test)` Callers Too)

During `odin build`, Odin strips `@(test)` procedures from the output binary, **but it still typechecks their bodies**. If you put `Fake_Probe_Data` inside `when ODIN_TEST { ... }` while leaving `@(test)` procedures that reference `Fake_Probe_Data` outside `when ODIN_TEST`, `odin build` fails with undeclared identifier errors!

The clean solution is to place both the test doubles and the `@(test)` procedures that use them inside `when ODIN_TEST { ... }`:

```odin
@require import "core:sync"
import "core:testing"
import "core:time"

when ODIN_TEST {
	Fake_Probe_Data :: struct { ... }
	fake_probe_proc :: proc(...) -> bool { ... }

	@(test)
	test_scan_with_fake_probe_sorted :: proc(t: ^testing.T) { ... }
}
```

And notice `@require import "core:sync"` in [src/scanner_test.odin](src/scanner_test.odin): during `odin build` (`ODIN_TEST == false`), nothing outside `when ODIN_TEST` references `sync`, so `@require` tells `-vet` that the conditional import is intentional.

### 2. Balance Fast Fake Tests with Real Socket Integration Tests

* **Deterministic unit tests** (`test_scan_with_fake_probe_sorted`, `test_scan_mid_scan_cancellation`, `test_resolve_host_with_fake_lookup`, `test_run_cli_with_fake_deps`, `test_run_cli_interrupted_during_lookup`, `test_run_cli_lookup_failure`) verify sorting, atomic counter claiming, mid scan cancellation, DNS failure handling, and exact `stdout`/`stderr` formatting in microseconds without touching the OS network stack.
* **Real socket tests** (`test_scan` and `test_run_cli_end_to_end_local_scan`) bind ephemeral loopback listeners with `net.listen_tcp({net.IP4_Loopback, 0})`, query the assigned port via `net.bound_endpoint(ln)`, and protect against hangs using `testing.set_fail_timeout(t, 5 * time.Second)`.

### 3. Clean Up Every Byte Under `ODIN_TEST_FAIL_ON_BAD_MEMORY=true`

* Always `defer delete(got)` on slices/dynamic arrays returned by `scan()`.
* Always `defer strings.builder_destroy(&stdout_buf)` when capturing output in `strings.Builder`.
* Always `defer net.close(ln)` on test listeners.

---

## Step 8: Verification and Next Challenges

Run the full check sequence from `port_scan/`:

```bash
# 1. Run all 15 unit and integration tests with -vet and leak failure enabled
./test.sh

# 2. Build the optimized release binary with -vet
./build.sh

# 3. Smoke test CLI help and a quick local scan
./dist/port_scan -h
./dist/port_scan -target 127.0.0.1 -ports 1-5 -timeout 100ms -workers 4
```

### Ideas to Take This Further

1. **Single threaded `poll()` multiplexer:** Instead of spawning 100 OS threads each polling 1 socket, keep a fixed batch of non blocking sockets in one `[]posix.pollfd` array and drive all 100 concurrent handshakes on a single thread.
2. **Banner grabbing:** When `SO_ERROR == 0`, issue a short non blocking `posix.recv()` (or `core:net.recv_tcp`) to read initial service banners (such as SSH or SMTP greetings).
3. **Windows support:** Isolate `dial_tcp_timeout` and `posix_lookup_host` behind `when ODIN_OS == .Windows` vs `else` blocks using `core:sys/windows` (`WSAPoll` / Winsock2) so the scanner builds natively on Windows too.
