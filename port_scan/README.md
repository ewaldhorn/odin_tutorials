# Port Scanner (Odin Native CLI Example)

This is a bit more involved, but I think it's a good introduction to Odin's systems level development support. Here we have a simple concurrent TPC port scanner, written in Odin, of course. We access OS-level network sockets, perform DNS resolution and deal with POSIX signals and OS threads. All in a native application, compiled by, well, Odin, of course!

Just so you know, I target POSIX, so I doubt that any of this will work on a Windows machine. You can SCAN Windows machines, I just mean I don't think you can build this for Windows. I don't have access to a Windows machine at the moment, so I can't test it. This targets Linux and Mac.

There's a step-by-step developer guide in [DEVELOPER.md](DEVELOPER.md) that walks through how I built this, and why I did some things the way I did, if you are interested. In this app, I also show how I usually go about testing Odin code, which explains some of the design decisions. Testability is always a concern for me, so I try to structure my code in such a way that it's easy to isolate and test.

It goes without saying that this should only be used against machines and networks you own or have explicit permission to scan. It defaults to `127.0.0.1` and only scans ports `1..1024` so that it doesn't take forever to run and test.

---

## Quick Start (Build, Run, and Test)

I assume you have `odin` installed and available on the path.

Build the binary into `dist/port_scan` (with `-vet` static checks and `-o:speed` optimization enabled):

```bash
./build.sh
```

Build and run in one step (all arguments after `./run.sh` are forwarded to the binary):

```bash
./run.sh -target 127.0.0.1 -ports 1-1024 -workers 100 -timeout 500ms
```

Run the full test suite (with `-vet` and strict memory leak/bad free checks enabled by default):

```bash
./test.sh
```

### Manual Odin Commands and Useful Test Flags

If you prefer calling `odin` directly instead of using the helper scripts:

```bash
# Build manually
mkdir -p dist
odin build src -vet -o:speed -out:dist/port_scan

# Run all tests with leak failure turned on
odin test src -vet -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true

# Run a single test by procedure name
odin test src -define:ODIN_TEST_NAMES=test_scan_with_fake_probe_sorted

# Run tests sequentially on 1 thread (handy when debugging timing or thread behavior)
odin test src -define:ODIN_TEST_THREADS=1

# Print memory usage statistics for every test, even when no leaks occur
odin test src -define:ODIN_TEST_ALWAYS_REPORT_MEMORY=true
```

---

## CLI Usage, Flags, and Exit Codes

```bash
# Display formatted help and defaults
./run.sh -h

# Scan a single port on loopback
./run.sh -target 127.0.0.1 -ports 8080

# Scan a port range with custom concurrency and a 250ms per port timeout
./run.sh -target 127.0.0.1 -ports 1-1024 -workers 200 -timeout 250ms

# Long flag and equals syntax also work (because core:flags runs in .Unix mode)
./run.sh --target=127.0.0.1 --ports=8000-9000 --timeout=1.5s
```

### Flags

| Flag | Default | Description |
| --- | --- | --- |
| `-target` | `127.0.0.1` | Hostname, IPv4 address, or IPv6 address (without a port) |
| `-ports` | `1-1024` | Single port (`80`) or inclusive range (`1-1024`) within `1..=65535` |
| `-timeout` | `1s` | Dial timeout per port (`ns`, `us`, `µs`, `ms`, `s`, `m`, `h`, or compound like `1m30s`, must be `> 0`) |
| `-workers` | `100` | Number of concurrent worker threads (must be `>= 1`) |

> **Flag parsing note:** Because `core:flags` parses options in `.Unix` mode, both `-flag value` and `--flag=value` are accepted. Note also that `core:flags` rejects empty option strings (such as `-target ""`) during flag parsing with exit code `2`, whereas whitespace only values (`-target "   "`) pass flag parsing and fail in `resolve_host()` with exit code `1`.

### Exit Codes

* `0`: No error or help was requested with `-h` / `--help`.
* `1`: Target host validation failed (such as an attached port like `127.0.0.1:80`) or DNS resolution failed.
* `2`: Invalid CLI flags, unexpected positional arguments, or out of range flag values (`-workers 0`, `-timeout 0s`, `-ports 99999`).
* `130`: Interrupted via `SIGINT` (`Ctrl+C`) or pre canceled flag. Any open ports discovered before interruption are still sorted and printed to `stdout`. Or at least should be, if my code is to be believed.

---

## Architecture and Data Flow

The binary separates process wiring (`main`) from testable application logic (`run`), and splits pure parsing from POSIX networking and threading (I am new to Mermaid charts, be kind):

```mermaid
flowchart TD
    Main["main() installs SIGINT handler and wraps stdout/stderr"] --> Run["run(cancel, args, stdout, stderr, deps)"]
    Run --> Flags["flags.parse(&opts, args, .Unix)"]
    Flags -- "Help_Request" --> Exit0["Print usage and exit 0"]
    Flags -- "Parse / Validation error" --> Exit2["Print error + usage and exit 2"]
    Flags -- "Valid options" --> Validate["Validate workers >= 1, parse_duration(), parse_port_range()"]
    Validate -- "Invalid value" --> Exit2b["Print error and exit 2"]
    Validate -- "Valid" --> Resolve["resolve_host(cancel, target, deps.lookup)"]
    Resolve -- "Empty, port suffix, or bad brackets" --> Exit1["Print resolve error and exit 1"]
    Resolve -- "IPv4 or IPv6 literal" --> FastPath["Populate sockaddr_storage with zero DNS"]
    Resolve -- "Hostname" --> CancelCheck{"is_canceled(cancel)?"}
    CancelCheck -- "Yes" --> Exit130a["Print interrupted message and exit 130"]
    CancelCheck -- "No" --> Lookup["deps.lookup or posix_lookup_host() via getaddrinfo"]
    Lookup -- "Failed" --> Exit1
    FastPath --> Scan["scan(cancel, Scan_Config)"]
    Lookup -- "Resolved_Host" --> Scan
    Scan --> Workers["Worker threads pull ports via sync.atomic_add(&next_port, 1)"]
    Workers --> Probe["deps.probe or dial_tcp_timeout() (O_NONBLOCK + connect + poll + SO_ERROR)"]
    Probe --> Sort["Collect open ports under Mutex, then slice.sort()"]
    Sort --> Output["Print sorted ports to stdout; exit 130 if canceled else 0"]
```

---

## Project Layout

I like to use a flat dir structure with `package main` for everything. This keeps things pretty simple, but I still get to put related items in a collective file. Like, for example, `duration.odin` handles parsing durations, which can be tricky, but is still in the `main` package so I don't need imports. It's just there, ready to rock.

The project consists of:

| File | Purpose |
| --- | --- |
| [ols.json](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/ols.json) | Odin Language Server (`ols`) configuration pointing `checker_path` at `src`. |
| [build.sh](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/build.sh) | Builds `dist/port_scan` with `-vet` and `-o:speed`. |
| [run.sh](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/run.sh) | Builds and runs `dist/port_scan`, forwarding all CLI arguments. |
| [test.sh](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/test.sh) | Runs `odin test src` with `-vet` and `-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true`. |
| [DEVELOPER.md](DEVELOPER.md) | Step by step developer tutorial, for anyone interested in building this from scratch. |
| [src/main.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/main.odin) | `Options`, `Run_Deps`, `SIGINT` signal handler, `run()`, and `main()`. |
| [src/port_range.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/port_range.odin) | `Port_Range` parsing (`parse_port_range`) and stack buffered formatting (`port_range_format`). |
| [src/duration.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/duration.odin) | Parses durations from text, returning `core:time.Duration` using `i128` overflow checks. |
| [src/resolver.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/resolver.odin) | Target validation, IPv4/IPv6 literal fast paths, `posix_lookup_host`, and `Lookup_Proc`. |
| [src/scanner.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/scanner.odin) | `Cancel_Flag`, `dial_tcp_timeout`, `Probe_Proc`, and the `core:thread` worker pool (`scan`). |
| [src/port_range_test.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/port_range_test.odin) | Unit tests for port ranges and durations. |
| [src/scanner_test.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/scanner_test.odin) | `when ODIN_TEST` fake probes/lookups, cancellation tests, and real loopback socket tests. |
| [src/main_test.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/main_test.odin) | CLI validation tests, in memory `Run_Deps` tests, and end to end local scan tests. |

---

## Deep Dive Walkthrough

### 1. Flag Parsing with `core:flags`

In [src/main.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/main.odin) we, declare an `Options` struct annotated with `usage:"..."` tags. This is how Odin allows us to handle program arguments in CLI apps:

```odin
Options :: struct {
	target:  string `usage:"Host or IP address to scan (default: 127.0.0.1)."`,
	ports:   string `usage:"Single port or inclusive range, such as 80 or 1-1024 (default: 1-1024)."`,
	timeout: string `usage:"Dial timeout per port, such as 500ms or 1s (default: 1s)."`,
	workers: int    `usage:"Number of concurrent worker threads (default: 100)."`,
}
```

In our code, we use `core:flags` to parse flags into matching struct fields. It does this via Odin's RTTI (Run Time Type Information) to match flags to struct fields and auto format help output via `flags.write_usage` when needed.

### 2. Why `dial_tcp_timeout` Uses POSIX Sockets Directly

While building this tool, I learned that Odin's `core:net.dial_tcp` performs a blocking `connect()`. So if something goes wrong, like a firewall causes packet loss, the `connect` action will hang for whatever the OS default is. That can be a whopping 75 seconds or even longer, and during that time it simply ignores everything, so the timeout or shutdown operations don't kick in.

To work around it, and to provide a way to cancel calls at will, `dial_tcp_timeout` in [src/scanner.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/scanner.odin) uses POSIX non blocking socket steps. You can read more about it at [non-blocking tcp sockets](https://oneuptime.com/blog/post/2026-03-20-non-blocking-tcp-socket-c/view):

1. Create a TCP socket (`posix.socket(host.family, .STREAM, .TCP)`) and remember to add a `defer posix.close(fd)` so every early return closes the file descriptor cleanly. Defer is your friend!
2. Enable `O_NONBLOCK` via `posix.fcntl` (`GETFL` then `SETFL` with `{.NONBLOCK}`).
3. Copy `host.addr` and set `sin_port` / `sin6_port` to `u16be(port)` (Odin's big endian integer type handles host to network byte order automatically).
4. Call `posix.connect()`. On localhost, a connection can complete immediately (`.OK`); otherwise POSIX returns `EINPROGRESS` (or `EWOULDBLOCK`).
5. Loop against a monotonic `time.tick_now()` deadline, calling `posix.poll(&pfd, 1, wait_ms)` with `{.OUT}` (`POLLOUT`), capping each wait at `POLL_SLICE_MS` (`50ms`) so cancellation is noticed quickly.
6. When `poll()` reports as ready (and neither `POLLERR` nor `POLLNVAL` is set), call `posix.getsockopt(fd, posix.SOL_SOCKET, .ERROR, &so_err, &so_err_len)` (`SO_ERROR`). A value of `0` confirms the TCP handshake succeeded.

This way, we still get a proper TCP handshake, but we are able to interrupt the process if we need to. We also have better insight into what's cooking so we don't sit around for a minute or more, waiting to find out what's going on.

### 3. Concurrency in Odin (`core:thread` + `sync.atomic_add`)

We need some way to work concurrently, since scanning a number of ports in sequence can take a long time. A single atomic counter is a simple and fast solution for this particular use-case:

* `scan()` places `Scan_State` on its own stack, initializing `next_port = cfg.ports.start`.
* Worker threads loop calling `port := sync.atomic_add(&state.next_port, 1)`. In Odin, `atomic_add` returns the *previous* value, so every thread claims a unique port until `port > state.end_port`.
* Open ports are appended to `open_ports: [dynamic]int` protected by `sync.Mutex`.
* When `num_workers == 1`, `scan()` skips thread creation and runs `run_worker(&state)` directly on the calling thread.
* Before `scan()` returns, every worker thread is joined and destroyed (`thread.join` and `thread.destroy`), guaranteeing `Scan_State` outlives all workers even though it lives on the stack.

### 4. Async Signal Safe `SIGINT` Handling

In [src/main.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/main.odin), `install_signal_handler()` registers `on_sigint` with `posix.sigaction(.SIGINT, &sa, nil)` using empty `sa.sa_flags = {}` (intentionally omitting `SA_RESTART` so blocking system calls such as `poll()` wake with `EINTR` rather than restarting silently).

Because POSIX invokes `on_sigint` asynchronously on an arbitrary thread state, the handler uses the C calling convention (`proc "c"`) and calls `cancel_flag_set(&sigint_cancel)` (`"contextless"`), which performs only a single `sync.atomic_store(&flag.canceled, true)`. Worker threads observe the flag through `sync.atomic_load` on every loop iteration and every `50ms` poll slice.

### 5. Host Validation and Platform Details (`resolver.odin`)

`resolve_host()` in [src/resolver.odin](file:///Users/ewaldhorn/repos/ewald/odin_tutorials/port_scan/src/resolver.odin) carefully handles edge cases before touching DNS:

* **Port rejection comes first**: `core:net.parse_ip4_address` accepts `a.b.c.d:port` strings and ignores the port, so `resolve_host()` rejects single colon targets (`127.0.0.1:80`, `:80`) and bracketed ports (`[::1]:80`) up front.
* **IPv6 scopes (`%zone`)**: Targets like `fe80::1%en0` split on `%` and resolve the interface index via `posix.if_nametoindex()`.
* **Cross POSIX `sockaddr` layout**: Darwin and BSD include a leading `sin_len` / `sin6_len` field that Linux omits; `when ODIN_OS != .Linux` sets those fields only on platforms that define them.
* **Pointer receiver for `resolved_host_ip`**: Because `ip_buf: [128]u8` lives inside `Resolved_Host`, passing `^Resolved_Host` prevents returning a `string` slice that points into a short lived by value parameter copy.

### 6. Explicit Memory Ownership and Zero Allocation Patterns

Odin gives you direct control over allocations, and `test.sh` enforces zero leaks via `-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true`:

* `port_range_format()` formats into a stack `[32]u8` buffer via `fmt.bprintf`.
* `format_ip_into_buf()` formats IP addresses using `strings.builder_from_bytes(dst)` backed by `host.ip_buf`.
* `to_cstring_with_buf()` copies normal hostnames and zone names into a stack buffer with a trailing NUL byte, only allocating on `context.temp_allocator` (and freeing with `defer delete`) for unusually long names.
* `scan()` accepts `allocator := context.allocator` and returns an owned `[dynamic]int` freed by the caller with `defer delete(open_ports)`.

### 7. Testing in Odin(`when ODIN_TEST` + Procedure Injection)

Odin has first-class support for testing, so we use test doubles with procedure pointers to inject our tests. 

We inject optional test doubles using procedure pointers plus `rawptr` user data (`Lookup_Proc`, `Probe_Proc`, and `Run_Deps`):

* Production callers pass nothing (defaulting to `nil` / `Run_Deps{}`), which automatically falls back to `posix_lookup_host` and `dial_tcp_timeout`.
* Unit tests supply `fake_lookup_proc` and `fake_probe_proc` wrapped inside `when ODIN_TEST { ... }` so test stubs are completely excluded from `odin build` binaries.
* Loopback integration tests bind real ephemeral sockets with `net.listen_tcp({net.IP4_Loopback, 0})` to verify end to end POSIX connect, closed port detection, and CLI output formatting.
