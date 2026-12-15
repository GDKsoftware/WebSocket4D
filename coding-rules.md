# Project coding rules

This page describes how the library is structured and where the hot path may work differently
from the rest of the code. The rules apply to all code in this repository;
[CONTRIBUTING.md](CONTRIBUTING.md) describes the general style.

## Conventions

- **One type with behaviour per unit.** Records that belong to a single class (options,
  slots, results) go into `<Unit>.Types`, for example `WebSocket4D.Tls.Types`.
- **Folders are layers.** `Source/Core` uses only the RTL; `Source/Socket` uses Core;
  `Source/Tls` and `Source/Platform` use Core and Socket; backends in `Source/Tls/<Backend>` use
  Core, Socket and Tls;
  `Source/Client` may use all of them, and `WebSocket4D.Defaults` sits on top. Never add a
  `uses` that points the other way.
- **Exception classes are grouped** in `WebSocket4D.Exceptions`. They are a small hierarchy with
  no behaviour beyond building their message, and callers catch them together.
- **Test units live in `Tests/<Folder>`, mirroring `Source/<Folder>`.** Consumers add the
  `Source` folders to their search path, and test units must not end up there.

## Platform-specific code

Code that differs per operating system never goes inside a routine. A `{$IFDEF}` in a method body
makes all platforms share one function: a change for one platform edits code that the others
compile too, and the branch for the platform you are not building is not even compiled until
someone builds for it. Platform differences are handled the way the TLS backend is, by injection:

- **One unit per platform, without directives.** Each implementation has its own unit
  (`WebSocket4D.Platform.Windows`, `WebSocket4D.Platform.Linux`, `WebSocket4D.Socket.Winsock`,
  `WebSocket4D.Socket.Linux`) and is compiled only for its own platform.
- **Shared code depends on the interface.** `IWsPlatform` (`WebSocket4D.Platform`) covers
  sockets, random bytes and shared libraries, and `TWebSocketClient.Create` takes it next to the
  TLS factory. A shared unit never names a platform unit.
- **The choice is made only at the top level**: in the `uses` and `contains` clauses of `.dpr`
  and `.dpk` files, and in `WebSocket4D.Defaults`, whose `uses` clause and type aliases are the
  only operating system directives in `Source`.
- **A new operating system dependency becomes a method of `IWsPlatform`**, implemented in every
  platform unit. Keep calls through the interface out of per-byte and per-message loops: the
  socket is called once per system call, and `FillRandom` once per 256 mask keys.

Directives that do not choose an operating system can stay where they are declarations, such as
`{$IFDEF CPU64BITS}` for a constant in `WebSocket4D.Zstd.Types`, and `{$WARN}`.

Choosing between two units of the same name through per-platform search paths or unit aliases
was considered and not used: a `.dpk` cannot list both files, and every project that uses the
library would need the same per-platform setting.

## Allowed only where stated

The exceptions below apply only where stated. Everywhere else (handshake, URL parsing, options,
events, samples, tests), the general style applies.

- **Pointers and pointer arithmetic** on the hot path: frame parsing, masking, UTF-8
  validation, inflate/deflate (zlib and zstd), SPSC queue and socket I/O. Reason: zero-copy
  parsing and word-at-a-time loops.
- **`var` parameters for growable buffers** passed into hot-path helpers. Reason: `SetLength`
  may move the array and the caller must see the new reference. A `var` parameter is passed by
  address, so it copies nothing.
- **Comments** only where they document how a protocol is implemented (RFC 6455, RFC 7692, the
  zlib-stream and zstd-stream formats) or something important that code cannot express:
  cache-line layout, memory ordering, thread ownership, buffer lifetime. API descriptions that
  restate the signature are not allowed.
- **No framework dependencies; `TArray<T>`/`SetLength` for collections.** Reason: the hot path
  needs flat arrays, and a transport library should not force a framework on consumers.
- **`on E: Exception` without re-raise at thread entry points and around user callbacks.**
  Reason: an exception escaping a worker thread or a user handler must not kill the connection
  silently; it is reported through `OnError` or turned into a close code.
- **Cracker classes for TLS handles**: `TIdSSLSocketAccess` with `TIdSSLContextAccess`
  (`WebSocket4D.Tls.Indy.Access`; two crackers in one unit, as they open up one library).
  Reason: Indy keeps the `PSSL` and `SSL_CTX` handles protected. The Indy session needs `PSSL`
  for direct non-blocking `SSL_read`/`SSL_write`, and `SSL_CTX` to load the Windows root store.
  Re-check on every Indy upgrade. TaurusTLS exposes `PSSL` through the public
  `TTaurusTLSSocket.SSL` property, so its backend needs no cracker.
