# Security policy

This page explains how to report a vulnerability in WebSocket4D, which versions receive fixes,
what the library protects against, and what your application has to take care of.

## Reporting a vulnerability

Report security issues privately, not in a public issue or pull request. Use GitHub's private
vulnerability reporting: **Security → Report a vulnerability** on this repository.

Include what you can of:

- what an attacker controls (the server, the network path, the URL, a callback) and what they
  can make the client do;
- the smallest input that shows it, for example the frames or the handshake response as bytes;
- the WebSocket4D commit or release, the Delphi version, the platform (Win32, Win64 or Linux64),
  and the TaurusTLS and OpenSSL versions if TLS is involved.

We will acknowledge the report, keep you informed while we work on a fix, and credit you in the
release notes if you want. Give us reasonable time to release a fix before you publish details.

## Supported versions

Fixes go into `main` and ship in the next release. Only the latest release receives
security fixes.

## What the library protects against

WebSocket4D treats everything it receives from the server as untrusted:

- Frames are parsed incrementally and checked against RFC 6455: masked server frames, reserved
  bits and opcodes, invalid lengths, oversized or fragmented control frames and invalid close
  codes fail the connection.
- Messages larger than `MaxMessageSize` close the connection with 1009. Decompressed output
  (permessage-deflate, zlib-stream, zstd-stream) counts against the same limit while it is being
  produced, so a small compressed message cannot expand without bound.
- Messages that wait in the queue count against `MaxQueueBytes`. At the limit the reader stops
  reading until the application releases a message, and a slot gives up a buffer larger than its
  share when its message is released, so the memory of one connection stays bounded however
  fast the server sends.
- A zstd-stream frame may declare a window of at most 2^`MaxZstdWindowLog` bytes (8 MB by
  default); a larger one closes the connection with 1009 before libzstd allocates it.
- The opening handshake (TCP connect, TLS handshake and upgrade response) must finish within
  `HandshakeTimeout`, so a server that answers byte by byte cannot hold `Connect` open. The host
  name lookup is the exception: it is bounded only by the operating system's resolver timeout.
- A send that the server does not take ends with `SendTimeout`, and `Close` and `Free` do not
  wait behind such a send for longer than `CloseTimeout`.
- The closing handshake must finish within `CloseTimeout`, counted from the first Close frame the
  client sends or receives. After that the client ends the connection and reports `OnClose`, so a
  server that keeps the connection open, or keeps sending, cannot hold it in the closing state.
- Text messages are validated as UTF-8 when `ValidateUtf8` is on (the default); close reasons
  are always validated.
- Mask keys come from the operating system's random source.
- For `wss://`, `TlsOptions.VerifyPeer` is on by default: the certificate chain is checked
  against the system's root certificates (the Windows root store, or OpenSSL's default
  certificate locations on Linux), and the certificate must match the host in the URL.
- With `TlsOptions.CaFile` set, the chain is checked against the CA certificates in that PEM file
  and no others: the system's root certificates are left out, so a certificate from a public CA
  is refused unless that CA is in the file. The host check stays on.
- The host check compares like with like. A URL with a host name is matched against the DNS
  entries in the certificate's subject alternative names, and a URL with an IP address against
  its IP entries; a certificate that only names the host is refused for a URL with the IP
  address, and a certificate that only names the IP address is refused for a URL with the host
  name.
- A `CaFile` that does not exist fails `Connect` before any network I/O; the client never falls
  back to the system's root certificates.

## What depends on your application

- **Libraries.** TLS uses OpenSSL 3 and zstd-stream uses libzstd; both are loaded at runtime and
  are not part of this repository. On Windows, ship builds from a source you trust, verify them
  against a published checksum where one exists, and replace them when their projects publish
  security fixes; the README names where the OpenSSL builds the tests ran with come from. On
  Linux, the distribution's packages bring the fixes. A TLS connection is as safe as the OpenSSL
  build it loads.
- **Where libraries are loaded from.** On Windows, put the DLLs next to your executable, or set
  the library folder (`GetOpenSSLLoader.OpenSSLPath` for OpenSSL, `TWsZstdLoader.LibraryFolder`
  for libzstd) to an absolute path you control. Do not point it at a folder that other users can
  write to.
- **The CA file.** Whoever can write `TlsOptions.CaFile` decides which servers the client trusts.
  Keep it where only an administrator or your installer can change it, and put only CA
  certificates in it that you would trust for any host name: a CA in the file can issue a
  certificate for every host the client connects to.
- **`VerifyPeer := False`** turns off the certificate and host name checks. Use it only for local
  testing.
- **Limits.** Choose `MaxMessageSize`, `MaxQueueBytes` and `QueueCapacity` for the messages you
  expect; the defaults (64 MB, 256 MB, 4096 slots) favour throughput over memory. In the worst
  case one connection holds about three times `MaxQueueBytes` plus twice `MaxMessageSize`.
- **Callbacks.** `OnReaderMessage`, `OnPong` and, in poll mode, `OnClose` run on the reader
  thread. Message payloads point into a queue slot and are valid only until `Release` or until
  the handler returns.
