// Target host validation, IP literal parsing, and DNS hostname resolution.
//
// Resolution follows three ordered stages:
// 1. Input validation: trims whitespace, strips IPv6 square brackets (such as "[::1]"), and
//    rejects targets that include a port suffix (such as "127.0.0.1:80" or "[::1]:80").
// 2. IP literal fast paths: parses IPv4 and IPv6 (with optional "%zone" scope IDs) directly into
//    a POSIX sockaddr_storage without performing any DNS queries or heap allocations.
// 3. Hostname lookup: checks cooperative cancellation and delegates to Lookup_Proc (defaulting
//    to posix_lookup_host using getaddrinfo and getnameinfo).
package main

import "core:mem"
import "core:net"
import "core:strings"
import "core:sys/posix"

// ================================================================================================
// Host Validation and Resolution

Resolve_Error :: enum {
	None,
	Empty_Host,
	Host_Has_Port,
	Invalid_Brackets,
	Invalid_Address,
	Canceled,
	Lookup_Failed,
	No_Addresses,
}

// Lookup_Proc defines an injectable hostname resolution procedure.
// Production code defaults to posix_lookup_host; tests can supply a deterministic stub.
Lookup_Proc :: #type proc(
	cancel:    ^Cancel_Flag,
	hostname:  string,
	user_data: rawptr,
) -> (host: Resolved_Host, err: Resolve_Error)

// Resolved_Host holds a POSIX socket address ready for connect(), plus its printable IP string.
// Storing the formatted IP inside an inline fixed array makes Resolved_Host a plain value type
// with zero heap allocations and no cleanup destructor.
Resolved_Host :: struct {
	family:   posix.AF,
	addr:     posix.sockaddr_storage,
	addr_len: posix.socklen_t,
	ip_buf:   [128]u8,
	ip_len:   int,
}

// resolved_host_ip returns a string slice view into h.ip_buf.
// Taking a pointer (^Resolved_Host) ensures the returned slice points at the caller's struct
// rather than a temporary by value copy that would go out of scope on return.
resolved_host_ip :: proc(h: ^Resolved_Host) -> string {
	return string(h.ip_buf[:h.ip_len])
}

// format_ip_into_buf formats a core:net Address into dst using a stack backed strings.Builder,
// avoiding any temporary or heap allocations.
@(private="file")
format_ip_into_buf :: proc(addr: net.Address, dst: []u8) -> int {
	b := strings.builder_from_bytes(dst)
	s := net.address_to_string(addr, &b)
	return len(s)
}

// to_cstring_with_buf writes s into stack_buf as a NUL terminated cstring when it fits, or clones
// onto context.temp_allocator when longer. Callers free only when `allocated` is true.
@(private="file")
to_cstring_with_buf :: proc(s: string, stack_buf: []u8) -> (cstr: cstring, allocated: bool) {
	if len(s) < len(stack_buf) {
		copy(stack_buf, s)
		stack_buf[len(s)] = 0
		return cstring(raw_data(stack_buf)), false
	}
	return strings.clone_to_cstring(s, context.temp_allocator), true
}

// resolve_host validates target (rejecting any port suffix) and resolves IP literals or hostnames.
// When lookup is nil, DNS lookups default to posix_lookup_host.
resolve_host :: proc(
	cancel:      ^Cancel_Flag,
	target:      string,
	lookup:      Lookup_Proc = nil,
	lookup_data: rawptr = nil,
) -> (host: Resolved_Host, err: Resolve_Error) {
	trimmed := strings.trim_space(target)
	if len(trimmed) == 0 {
		return {}, .Empty_Host
	}

	// Reject explicit host:port strings and unwrap bracketed IPv6 literals such as "[::1]".
	if strings.has_prefix(trimmed, "[") {
		close_idx := strings.index_byte(trimmed, ']')
		if close_idx == -1 {
			return {}, .Invalid_Brackets
		}
		if close_idx + 1 < len(trimmed) {
			if trimmed[close_idx + 1] == ':' {
				return {}, .Host_Has_Port
			}
			return {}, .Invalid_Brackets
		}
		trimmed = trimmed[1:close_idx]
		if len(trimmed) == 0 {
			return {}, .Empty_Host
		}
	} else {
		// Any single colon (such as ":80", "127.0.0.1:80", or "host:80") means a port was supplied.
		// Valid unbracketed IPv6 literals always contain at least two colons.
		colon_count := 0
		for i in 0 ..< len(trimmed) {
			if trimmed[i] == ':' {
				colon_count += 1
			}
		}
		if colon_count == 1 {
			return {}, .Host_Has_Port
		}
	}

	// Fast path 1: IPv4 literal.
	// This runs after port rejection because core:net.parse_ip4_address accepts "ip:port" strings
	// and silently discards the port. IP literals skip cancellation checks to match Go's resolver.
	if ip4, ok4 := net.parse_ip4_address(trimmed); ok4 {
		host.family = .INET
		host.addr_len = size_of(posix.sockaddr_in)

		sin := (^posix.sockaddr_in)(&host.addr)
		sin.sin_family = .INET
		sin.sin_addr = transmute(posix.in_addr)ip4
		// BSD and Darwin sockaddr structs include a leading sin_len byte that Linux omits.
		when ODIN_OS != .Linux {
			sin.sin_len = size_of(posix.sockaddr_in)
		}

		host.ip_len = format_ip_into_buf(ip4, host.ip_buf[:])
		return host, .None
	}

	// Fast path 2: IPv6 literal with optional "%zone" scope identifier (such as "fe80::1%en0").
	ip_part := trimmed
	zone := ""
	has_zone := false
	if pct_idx := strings.index_byte(trimmed, '%'); pct_idx != -1 {
		has_zone = true
		ip_part = trimmed[:pct_idx]
		zone = trimmed[pct_idx + 1:]
		if len(zone) == 0 {
			return {}, .Invalid_Address
		}
	}

	if ip6, ok6 := net.parse_ip6_address(ip_part); ok6 {
		host.family = .INET6
		host.addr_len = size_of(posix.sockaddr_in6)

		sin6 := (^posix.sockaddr_in6)(&host.addr)
		sin6.sin6_family = .INET6
		sin6.sin6_addr = transmute(posix.in6_addr)ip6
		when ODIN_OS != .Linux {
			sin6.sin6_len = size_of(posix.sockaddr_in6)
		}

		if has_zone {
			zone_buf: [64]u8
			c_zone, zone_alloc := to_cstring_with_buf(zone, zone_buf[:])
			defer if zone_alloc {
				delete(c_zone, context.temp_allocator)
			}
			// Maps an interface name like "en0" to its numeric kernel interface index (0 if unknown).
			sin6.sin6_scope_id = posix.if_nametoindex(c_zone)
		}

		n := format_ip_into_buf(ip6, host.ip_buf[:])
		if has_zone && n + 1 + len(zone) <= len(host.ip_buf) {
			host.ip_buf[n] = '%'
			copy(host.ip_buf[n + 1:], zone)
			n += 1 + len(zone)
		}
		host.ip_len = n
		return host, .None
	}

	if has_zone {
		return {}, .Invalid_Address
	}

	// Slow path: DNS lookup (injected lookup proc in tests, or posix_lookup_host in production).
	// Checked before invoking DNS so a pre canceled caller skips network I/O completely.
	if is_canceled(cancel) {
		return {}, .Canceled
	}

	lookup_fn := lookup
	if lookup_fn == nil {
		lookup_fn = posix_lookup_host
	}
	return lookup_fn(cancel, trimmed, lookup_data)
}

// posix_lookup_host performs an OS DNS lookup via POSIX getaddrinfo() and formats the first
// usable IPv4 or IPv6 address string via getnameinfo(.NUMERICHOST).
posix_lookup_host :: proc(
	cancel:   ^Cancel_Flag,
	hostname: string,
	_:        rawptr = nil,
) -> (host: Resolved_Host, err: Resolve_Error) {
	host_buf: [256]u8
	c_host, host_alloc := to_cstring_with_buf(hostname, host_buf[:])
	defer if host_alloc {
		delete(c_host, context.temp_allocator)
	}

	hints := posix.addrinfo {
		ai_family   = .UNSPEC,
		ai_socktype = .STREAM,
	}
	res: ^posix.addrinfo
	gai_err := posix.getaddrinfo(c_host, nil, &hints, &res)
	if gai_err != .NONE {
		if is_canceled(cancel) {
			return {}, .Canceled
		}
		return {}, .Lookup_Failed
	}
	defer posix.freeaddrinfo(res)

	for rp := res; rp != nil; rp = rp.ai_next {
		if rp.ai_family != .INET && rp.ai_family != .INET6 {
			continue
		}
		if rp.ai_addr == nil || int(rp.ai_addrlen) > size_of(host.addr) {
			continue
		}

		host.family = rp.ai_family
		host.addr_len = rp.ai_addrlen
		mem.copy(&host.addr, rp.ai_addr, int(rp.ai_addrlen))

		ni_err := posix.getnameinfo(
			rp.ai_addr,
			rp.ai_addrlen,
			raw_data(host.ip_buf[:]),
			posix.socklen_t(len(host.ip_buf)),
			nil,
			0,
			{.NUMERICHOST},
		)
		if ni_err == .NONE {
			host.ip_len = len(cstring(raw_data(host.ip_buf[:])))
		}
		return host, .None
	}

	return {}, .No_Addresses
}
