# WebSocket4D

<img src="logo.png" align="right" width="128" alt="WebSocket4D logo"/>

WebSocket4D is a WebSocket client (RFC 6455) for Delphi on Windows and Linux, tested with RAD
Studio 11.3, 12 and 13.
The repository is laid out for a server as well, but so far it contains only the client: the
protocol code in `Source/Core` has no client or network dependencies, so a server can reuse it
later.

[![License](https://img.shields.io/badge/license-MIT-65BA13)](LICENSE) [![Release](https://img.shields.io/github/v/release/GDKsoftware/WebSocket4D?color=002151)](https://github.com/GDKsoftware/WebSocket4D/releases) ![Delphi](https://img.shields.io/badge/Delphi-11.3%20%7C%2012%20%7C%2013-red)

Each connection has its own reader thread. It parses frames straight from the socket buffer into
the reusable slots of a lock-free single-producer/single-consumer queue, so in steady state
receiving allocates nothing, and messages arrive in the order the server sent them. Your code
takes messages from that queue on its own thread, or the client starts a dispatch thread that
passes each message to `OnMessage`. Before a message is queued, the reader thread runs
`OnReaderMessage`, for work that must not wait behind a slow consumer, such as heartbeats.
Sending is safe from any thread.

The client supports per-message compression (RFC 7692) and the whole-connection zlib and zstd
streams that Discord's gateway uses. Its constructor takes two objects: a TLS factory and a
platform. The TLS factory creates the TLS session of each `wss://` connection. The factory that
comes with the library, in `Source\Tls\TaurusTLS`, uses
[TaurusTLS](https://github.com/TaurusTLS-Developers/TaurusTLS) with OpenSSL 3 on Windows and
Linux. The certificate and host name are verified against the system's root certificates by
default, or against your own CA file, and after the handshake the client reads and writes OpenSSL
directly, without Indy's buffers in between. The platform supplies what the client needs from the
operating system: the socket calls, random bytes for mask keys, and loading libzstd.
`TWsDefaults.CreateClient` picks both for the platform you compile for.

## Requirements

WebSocket4D runs on Windows, as Win64 or Win32, and on Linux, as Linux64. It is built and tested
with RAD Studio 11.3, 12 and 13: the unit tests pass on Win32 and Win64 with each of them, and on
Linux64 with RAD Studio 13. 10.3 and 10.4 may work but are not tested; because the code uses
inline variables and constants, 10.3 Rio is the oldest version it can work with at all.

The library needs two things that do not ship with Delphi:

- [TaurusTLS](https://github.com/TaurusTLS-Developers/TaurusTLS) 1.1.62 or a later 1.1 release,
  which the TLS backend and `WebSocket4D.Defaults` compile against. The repository carries it as
  the submodule `lib/taurustls`, pinned at tag `1.1.0.62`.
- For `wss://`, the OpenSSL 3 libraries at runtime (see [TLS](#tls)); for `compress=zstd-stream`,
  libzstd (see [Compression](#compression)). Plain `ws://` connections load neither.

On Linux, as of December 2026, the unit tests were run on Ubuntu 24.04 (OpenSSL 3.0) and, with a
live connection, on Ubuntu 26.04 under WSL (glibc 2.43, OpenSSL 3.5.5, zstd 1.5.7); other
distributions are untested. The client draws its mask keys from `getentropy`, so it needs glibc
2.25 or later. The Linux64 build is slower than the Win64 build of the same code;
[Benchmarks](#benchmarks) has the numbers and the reason.

## Installation

You can use the library from source, as runtime packages, or through
[DPM](https://docs.delphi.dev/), the Delphi package manager.

Clone with the submodule, or fetch it afterwards:

```bat
git clone --recurse-submodules https://github.com/GDKsoftware/WebSocket4D.git
git submodule update --init lib/taurustls
```

From source, add these folders to your project's search path:

```text
Source;Source\Core;Source\Client;Source\Socket;Source\Platform;Source\Tls;Source\Tls\TaurusTLS;lib\taurustls\Source
```

`Source\Core` needs only the RTL. Some units compile for one platform only:
`WebSocket4D.Socket.Winsock` and `WebSocket4D.Platform.Windows` for Windows, and
`WebSocket4D.Socket.Linux` and `WebSocket4D.Platform.Linux` for Linux. The compiler compiles only
the units your code uses, so the folders above work for both. If a TaurusTLS from GetIt or another
copy is on the IDE's library path as well, make sure the project's search path comes first: the
backend needs TaurusTLS 1.1.62 or later.

The `packages` folder has one runtime package, `WebSocket4D`, for Win32, Win64 and Linux64. There
is no design-time package, because the library has no components.

| Package | Contains | Requires |
|---|---|---|
| `packages\WebSocket4D.dproj` | Core, client, sockets, the platform units of the target, the TLS abstraction with the TaurusTLS backend, and `WebSocket4D.Defaults` | `rtl` and Indy, which ship with Delphi, and `TaurusTLS_RT` |

Build `TaurusTLS_RT` first, from the folder of your Delphi version in `lib\taurustls\Packages`
(`d11`, `d12`, `d13`); `WebSocket4D.groupproj` lists the one for RAD Studio 13 ahead of
`WebSocket4D`. The package uses `{$LIBSUFFIX AUTO}`, so the BPL name carries the compiler version,
for example `WebSocket4D370.bpl` for RAD Studio 13.

With DPM, install the package `GDK.WebSocket4D`:

```bat
dpm install GDK.WebSocket4D c:\myprojects\project1.dproj
```

DPM builds the `WebSocket4D` package for RAD Studio 11 to 13, Win32 and Win64. Indy is declared as
a bundled dependency, so DPM uses the Indy that ships with Delphi. TaurusTLS is a dependency on
its DPM package, version 1.1.62 or a later 1.1 release: DPM installs the newest of those, or keeps
the one your project already has. A project that has an older TaurusTLS gets a package conflict
from DPM; update TaurusTLS in that project first. The package includes `WebSocket4D.Defaults`, so
`TWsDefaults.CreateClient` works as shown below.

Two things to know when you install for RAD Studio 13:

- DPM also builds the design-time package of TaurusTLS, and that build calls Microsoft's resource
  compiler `rc.exe`, which RAD Studio 13 does not ship (the Windows SDK has one). The install
  stops with `Unable to invoke rc.exe`; with an `rc.exe` in the `bin` folder of RAD Studio 13 it
  succeeds.
- DPM reads the compiler from `ProjectVersion` in the `.dproj` and takes 20.0 to 20.3 for
  RAD Studio 12. If your RAD Studio 13 project has such a value, name the compiler on the first
  install. DPM stores it in the project and uses it from then on:

  ```bat
  dpm install GDK.WebSocket4D c:\myprojects\project1.dproj -compiler=13.0
  ```

If you distribute a program built with WebSocket4D in binary form, the licences of two libraries
that end up in it ask for a notice. TaurusTLS and Indy are each dual licensed, under a modified
BSD licence or MPL 1.1. The BSD licence requires that the documentation, about box or other
materials of a binary distribution reproduce the copyright notice, the list of conditions and the
disclaimer. The notices are
"Portions of this software are Copyright (c) 2024 TaurusTLS Developers" and "Portions of this
software are Copyright (c) 1993 - 2018, Chad Z. Hower (Kudzu) and the Indy Pit Crew"; the full
texts are in TaurusTLS's and Indy's licence files. OpenSSL, which you ship as separate libraries,
is under the Apache License 2.0.

## Getting started

Connect, then take messages from the queue on your own thread. The examples create the client
with `TWsDefaults.CreateClient`, which uses the TaurusTLS backend and the platform of the target
(see [Platform](#platform)):

```delphi
uses
  WebSocket4D.Types,
  WebSocket4D.SpscQueue,   // lets the compiler inline TryPeek and Release
  WebSocket4D.Client,
  WebSocket4D.Defaults;

const Client = TWsDefaults.CreateClient;
try
  Client.Connect('wss://example.com/socket');

  var Msg: TWsMessage;
  while Client.State <> TWsState.Closed do
  begin
    if Client.WaitPeek(Msg, 250) then
    begin
      Writeln(Msg.AsString);   // Msg.Payload / Msg.Len stay valid until Release
      Client.Release;
    end;
  end;

  // Messages received before the close are still queued
  while Client.TryPeek(Msg) do
  begin
    Writeln(Msg.AsString);
    Client.Release;
  end;
finally
  Client.Free;
end;
```

`WaitPeek` waits up to the given number of milliseconds for a message. The message stays valid
until you call `Release`, which hands its slot back to the reader. `TryPeek` does the same without
waiting, and `Drain` handles every waiting message in one call and releases each one for you.

The connection can close while messages are still in the queue, and they stay readable after the
close. That is why the example reads the queue once more after the loop. `IsOpen` turns `False`
as soon as the close handshake starts; `State` becomes `Closed` only after the reader has queued
its last message, so the loop above waits for `State` rather than `IsOpen`.

If you would rather not poll, let the client start a dispatch thread that calls `OnMessage`:

```delphi
Client.DispatchMode := TWsDispatchMode.Thread;
Client.OnMessage :=
  procedure(const Msg: TWsMessage)
  begin
    HandlePayload(Msg.Payload, Msg.Len);
  end;
```

Assign `OnMessage` before `Connect`: in this mode, `Connect` raises `EWebSocketError` without it,
because messages would otherwise be discarded. The message is released when the handler returns,
and an exception in the handler is reported through `OnError`. `SendText`, `SendBinary` and `Ping` may be called from any thread; a lock
keeps their frames apart.

### Heartbeats and the reader thread

Protocol logic on top of WebSocket, such as heartbeats, stays in your application. The reader
thread runs `OnReaderMessage` for every message before it is queued, so you can read the few
fields you need (a message type, a sequence number, an interval) the moment a message arrives.
Send the heartbeats themselves from your own timer thread; that way they never wait behind a
slow consumer. Keep `OnReaderMessage` short, because every message waits for it.

Assign `OnMessage` and `OnReaderMessage` before `Connect`. While the client is connected, assigning
either raises `EWebSocketError`, because the reader and dispatch threads may be running the old
handler. This also applies after the server closed the connection, until you call `Disconnect`.

The DiscordHello sample does exactly this against a live gateway:
[`DiscordHello.Scanner.pas`](Samples/DiscordHello/DiscordHello.Scanner.pas) reads the fields
without allocating, and [`DiscordHello.Heartbeat.pas`](Samples/DiscordHello/DiscordHello.Heartbeat.pas)
sends the heartbeats. The other sample, EchoBench, is a local test server with functional checks
and the benchmark below. [CONTRIBUTING.md](CONTRIBUTING.md#build-and-test) explains how to build
and run both.

## TLS

For a `wss://` URL, the client asks its TLS factory for a new session on every connect. The
library's backend is `TWsTaurusTlsFactory` (unit `WebSocket4D.Tls.TaurusTLS.Factory`), which uses
TaurusTLS 1.1 and OpenSSL 3.0 or later on Windows and Linux; `TWsDefaults.CreateClient` uses it.

| Platform | OpenSSL libraries |
|---|---|
| Win64 | `libssl-3-x64.dll` and `libcrypto-3-x64.dll` next to the executable |
| Win32 | `libssl-3.dll` and `libcrypto-3.dll` next to the executable |
| Linux64 | The distribution's `libssl.so.3` and `libcrypto.so.3` |

For Windows, the TaurusTLS developers publish OpenSSL builds in the
[OpenSSL-Distribution](https://github.com/TaurusTLS-Developers/OpenSSL-Distribution) repository.
The DLLs are in the root of each zip and
carry an Authenticode signature; they are built against the dynamic Visual C++ runtime. The unit
tests run with OpenSSL 3.5.10 from that repository:

| Download | SHA-256 of the zip |
|---|---|
| [`openssl-3.5.10-Windows-x64.zip`](https://github.com/TaurusTLS-Developers/OpenSSL-Distribution/releases/download/v3.5.10/openssl-3.5.10-Windows-x64.zip) | `7B52E60601D29CB792A30E7E66C5E0C9EA6DD7BF064930820875F7A0F6B314A7` |
| [`openssl-3.5.10-Windows-x86.zip`](https://github.com/TaurusTLS-Developers/OpenSSL-Distribution/releases/download/v3.5.10/openssl-3.5.10-Windows-x86.zip) | `7D1347EE4CE9D150066FBA5AF078DD57DEE8785369B577866966C7051F5925AC` |

OpenSSL publishes security fixes several times a year. Ship the newest release of the branch you
use, from a source you trust, check its hash, and replace it when a fix comes out; the table
names the build the tests ran with, which is not a recommendation to stay on it.
[SECURITY.md](SECURITY.md) has more on this.

TaurusTLS loads OpenSSL once per process. On Linux it finds the system's OpenSSL through the
dynamic linker's search path. On Windows, if the DLLs are not next to the executable, set their
folder once at startup, before the first `wss://` connect:

```delphi
uses
  TaurusTLSLoader;

GetOpenSSLLoader.OpenSSLPath := 'C:\MyApp\lib';
```

The backend checks the library on every `wss://` connect, before any network I/O. If the
libraries are missing or TaurusTLS cannot use them, `Connect` raises `EWebSocketTlsLibraryError`,
which names the libraries, the reason and how to set the folder. A later `Connect` searches
again, so it succeeds once the libraries are in place.

With `TlsOptions.VerifyPeer` on, which is the default, the certificate chain is checked against
the system's root certificates and the certificate must match the host in the URL. On Windows the
roots are the Windows root store; on Linux, OpenSSL's default certificate locations, which the
`ca-certificates` package fills on Debian and Ubuntu.

To trust your own certificate authority, for example for a server inside your network, set
`TlsOptions.CaFile` to a PEM file with one or more CA certificates:

```delphi
var Options := Client.TlsOptions;
Options.CaFile := 'C:\MyApp\ca.pem';
Client.TlsOptions := Options;
```

The file replaces the system's root certificates for that client: a server whose certificate
chains to a public CA that is not in the file is refused. `Connect` raises `EWebSocketError`
before any network I/O when the file does not exist. The host check stays on. A URL with a host
name needs that name as a DNS entry in the certificate's subject alternative names, and a URL
with an IP address needs that address as an IP entry; a certificate with only the host name is
refused for a URL with the IP address, and the other way around.

To use another TLS library, implement `IWsTlsFactory` (`WebSocket4D.Tls.Factory`) and
`IWsTlsSession` (`WebSocket4D.Tls.Session`) and pass the factory to
`TWsDefaults.CreateClient(TlsFactory)`. In `Attach`, a session installs an IOHandler that
descends from Indy's `TIdSSLIOHandlerSocketBase`. The transport turns on its `PassThrough`, opens
the TCP connection, and then starts the TLS handshake by turning `PassThrough` off, so the
handshake deadline can cut it off. After the handshake, `PrepareIo` receives the connection's
`IWsSocket`, whose `LastError` tells a TCP close without `close_notify` from a failed call, and
the session serves non-blocking `Read`/`Write` calls on the raw `SSL` handle.

## Platform

Everything the client needs from the operating system goes through `IWsPlatform` (unit
`WebSocket4D.Platform`). It wraps the socket of each connection in an `IWsSocket`, fills the
buffer of mask keys from the system's random source, and loads libzstd through its `Libraries`
(`IWsLibraryLoader`). The constructor takes it as its second argument, the same way it takes the
TLS factory, so the library itself never decides which platform it runs on. Name resolution, the
TCP connect and the TLS handshake still go through Indy. Two implementations come with the
library:

| Platform | Class (unit) | Sockets | Random bytes | Libraries |
|---|---|---|---|---|
| Windows | `TWsWindowsPlatform` (`WebSocket4D.Platform.Windows`) | Winsock; waits with `select` | `RtlGenRandom` | `LoadLibrary`, `libzstd.dll` |
| Linux | `TWsLinuxPlatform` (`WebSocket4D.Platform.Linux`) | POSIX sockets; waits with `poll` | `getentropy` | `dlopen`, `libzstd.so.1` |

`TWsDefaults` (unit `WebSocket4D.Defaults`, in the `Source` folder) creates the platform and TLS
factory for the target you compile for. `TWsDefaults.CreateClient` is short for
`TWebSocketClient.Create(TWsDefaults.TlsFactory, TWsDefaults.Platform)`, and
`TWsDefaults.CreateClient(TlsFactory)` keeps the platform and takes your own TLS factory. It is the
only unit that chooses by platform, so it is optional: code that passes its own objects does not
need it.

```delphi
const TlsFactory: IWsTlsFactory = TWsTaurusTlsFactory.Create;
const Platform: IWsPlatform = TWsLinuxPlatform.Create;
const Client = TWebSocketClient.Create(TlsFactory, Platform);
```

On Linux, a write to a connection the peer has closed raises `SIGPIPE`, whose default action ends
the process. Plain `ws://` sends avoid it with `MSG_NOSIGNAL`. OpenSSL writes to the socket
itself, so before a thread reads, writes or disconnects through TLS, the client blocks `SIGPIPE`
for that thread; the write then fails with an error instead. The process's signal handling is left
alone, but a thread of yours that has connected, sent or disconnected on a `wss://` connection keeps
`SIGPIPE` blocked afterwards.

To replace the platform, for example to count or fail socket calls in a test, implement
`IWsPlatform` and pass it to the constructor in the same way.

## Compression

WebSocket4D supports two kinds of compression: per-message compression, which is part of the
WebSocket standard, and stream compression, which some servers use instead.

Per-message compression (`permessage-deflate`, RFC 7692) is negotiated in the handshake. Set
`UsePerMessageDeflate` to offer it. If the server accepts, the client inflates the compressed
messages it receives and compresses the messages it sends, except those smaller than
`DeflateMinSize` (128 bytes by default).

Stream compression treats the whole connection as one zlib or zstd stream; this is the scheme
Discord's gateway uses. The client turns it on when the URL contains `compress=zlib-stream` or
`compress=zstd-stream`, or when you set `TransportCompression` to `ZlibStream` or `ZstdStream`.
If you set the property and the URL asks for the other one, `Connect` raises.

zlib comes with Delphi, but zstd does not, so `compress=zstd-stream` loads libzstd (zstd 1.4.0 or
later) at runtime; connections without zstd never need it. On Linux, install the zstd library
package of your distribution (`libzstd1` on Debian and Ubuntu), which provides `libzstd.so.1`. On
Windows, use `libzstd.dll` from the official build in the
[facebook/zstd releases](https://github.com/facebook/zstd/releases) (`zstd-v<version>-win64.zip`
or `-win32.zip`, file `dll\libzstd.dll`) and match the bitness of your executable. The zips are
not signed and the release publishes no checksum for them, so pin the SHA-256 you verified (for
v1.5.7, the package manifests of Scoop list the same hashes as the download).

On Windows, put the DLL next to the executable. On either platform you can set the folder once at
startup instead:

```delphi
uses
  WebSocket4D.Zstd.Loader;

TWsZstdLoader.LibraryFolder := 'C:\MyApp\lib';
```

Like the TLS backend, the zstd decoder is checked before any network I/O: `Connect` loads the
library once per process, binds every function the decoder calls and checks the version. If
anything is missing, it raises `EWebSocketCompressionLibraryError`, which names the library, the
reason and how to set the folder.

A zstd frame header declares the window the decoder must keep, and libzstd allocates it before it
decodes a byte. Left at zstd's own limit, a server could make the client reserve 128 MB per
connection. `MaxZstdWindowLog` caps the window at 2^`MaxZstdWindowLog` bytes: 23 (8 MB) by
default, the size RFC 8878 recommends decoders support. A frame that asks for more closes the
connection with 1009, like a message above `MaxMessageSize`. Discord's gateway declares a 64 KB
window, well within the default.

## Configuration

Set these properties before you call `Connect`:

| Property | Default | Meaning |
|---|---|---|
| `DispatchMode` | `Poll` | `Thread` starts a dispatch thread that calls `OnMessage` |
| `Headers` | empty | Extra request headers, one per line as `Name: value` or `Name=value` (what `Headers.Values['Name'] := 'value'` writes). The name must be a valid HTTP field name and the value may not contain control characters other than a tab. Headers the client sends itself (`Host`, `Upgrade`, `Connection` and the `Sec-WebSocket-*` headers) cannot be added; use `Protocols` for the subprotocol |
| `Protocols` | empty | Subprotocols to offer, comma-separated in order of preference, for example `v2.chat, chat`. Each name must be a non-empty HTTP token and appear once; spaces or tabs around the commas are allowed. `Protocol` holds the one the server selected |
| `QueueCapacity` | 4096 | Slots in the queue, rounded up to a power of two |
| `MaxQueueBytes` | 256 MB | Payload bytes the queue holds before the reader waits for your code to release messages. One message always fits, whatever its size |
| `ReceiveBufferSize` | 256 KB | Bytes per socket read |
| `MaxMessageSize` | 64 MB | Larger messages close the connection with 1009 |
| `ValidateUtf8` | `True` | Strict UTF-8 check of text messages, with an ASCII fast path |
| `UsePerMessageDeflate` | `False` | Offer `permessage-deflate` |
| `DeflateMinSize` | 128 bytes | Smaller messages are sent uncompressed |
| `TransportCompression` | `None` | Stream compression: `ZlibStream`, `ZstdStream`, or `None` to take it from the URL |
| `MaxZstdWindowLog` | 23 (8 MB) | zstd-stream only: largest window a frame may declare, as a power of two from 10 to 31 (30 on Win32). A larger window closes the connection with 1009 |
| `TlsOptions.VerifyPeer` | `True` | Verify the certificate and host name |
| `TlsOptions.CaFile` | empty | PEM file with the CA certificates a server certificate may chain to, in place of the system's root certificates. Empty uses the system's root certificates. Used when `VerifyPeer` is on (see [TLS](#tls)) |
| `ConnectTimeout` | 10 s | Limit for the TCP connect and for each read during the TLS handshake |
| `HandshakeTimeout` | 15 s | Limit for the whole opening handshake: TCP connect, TLS handshake and the server's upgrade response together. A server that sends its answer slowly cannot stretch it. The host name lookup is not cut off: a slow DNS server can make `Connect` take longer, up to the operating system's resolver timeout |
| `SendTimeout` | 30 s | Limit for a send the server does not take. Without TLS it applies to each 64 KB of a frame, with TLS to a stretch in which nothing is written, so a large message on a slow connection may take longer in total. When it passes, the send raises `EWebSocketTransportError` and the connection ends |
| `CloseTimeout` | 3 s | Deadline for the closing handshake, counted from the first Close frame the client sends or receives. When it passes, the client ends the connection and `OnClose` follows, whatever the server still sends; if the server's Close frame is missing by then, `OnClose` reports `WasClean = False` and the reason `Connection lost`. A send that is stuck at that moment is cut off with the connection. The deadline applies when the value is greater than zero |

`QueueCapacity` and `MaxQueueBytes` decide how much memory the client holds on to. When every
slot is taken, or the messages that wait in the queue add up to `MaxQueueBytes`, the reader waits
for your code to release one, which slows the server down through TCP flow control; no message is
dropped. A message larger than `MaxQueueBytes` still arrives, once the queue is empty.

Each slot keeps its buffer for the next message, up to `MaxQueueBytes` divided by the number of
slots and never more than 4 MB; a larger buffer is freed when you release its message. With the
defaults that is 64 KB per slot. If your messages are larger and you want to receive them without
an allocation each, use fewer slots or raise `MaxQueueBytes`: 256 slots keep 1 MB each. Buffers
grow by doubling, so in the worst case the queue holds about three times `MaxQueueBytes` plus
twice `MaxMessageSize`.

The client reports through these events: `OnOpen`, `OnMessage`, `OnReaderMessage`, `OnPong`,
`OnClose(Code, Reason, WasClean)` and `OnError`. `OnReaderMessage` and `OnPong` run on the reader
thread and `OnMessage` on the dispatch thread. `OnClose` runs on the reader thread in poll mode,
and on the dispatch thread after the last message in dispatch mode. Do not free the client from
inside an event.

## Errors

The library's own exceptions descend from `EWebSocketError` (unit `WebSocket4D.Exceptions`). Only
some of the ones `Connect` can raise are worth a retry, so a reconnect loop should look at the
class:

| Class | When | Retry? |
|---|---|---|
| `EWebSocketTransportError` | DNS failure, refused or timed-out connection, failed TLS handshake (including a rejected certificate), socket errors, a send the server did not take within `SendTimeout`. Indy's original exception is in `InnerException` | Yes |
| `EWebSocketHandshakeError` | The handshake did not complete within `HandshakeTimeout`, the connection closed during it, or the server did not accept the upgrade (a status other than 101, or an invalid upgrade response) | Depends on the status |
| `EWebSocketTlsLibraryError` | The OpenSSL libraries are missing, or TaurusTLS cannot use them | No |
| `EWebSocketCompressionLibraryError` | libzstd (`libzstd.dll`, `libzstd.so.1`) is missing, too old or incomplete | No |
| `EWebSocketError` | A nil TLS factory or platform passed to the constructor, no URL or an invalid URL, a size option, `HandshakeTimeout` or `SendTimeout` that is not greater than zero, a `MaxZstdWindowLog` outside the range zstd supports, a `TlsOptions.CaFile` that does not exist, `TransportCompression` disagreeing with the URL, a header line without a valid name, with a control character in the value, or with a header the client sends itself, a `Protocols` list with an empty, invalid or repeated name, a TLS session whose `Attach` installs no `TIdSSLIOHandlerSocketBase`, `DispatchMode` `Thread` without `OnMessage`, `Connect` called while already connected, or `OnMessage` or `OnReaderMessage` assigned while connected | No |

The two library errors descend from `EWebSocketLibraryError` rather than from
`EWebSocketTransportError` on purpose: retrying cannot bring back a missing library. Once the
connection is open, errors reach you through `OnError` and `OnClose` instead of exceptions.

## How it works

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) shows the main types in a diagram and follows a
connection through connecting, receiving and sending.

## Conformance

The client is tested against [Autobahn|Testsuite](https://github.com/crossbario/autobahn-testsuite),
the standard WebSocket conformance suite. As of version 2.0.1 (Win64 Release), the client runs
all 517 cases, including performance (9.x) and permessage-deflate (12.x,
13.x), and none fail: 507 are OK, 3 informational and 7 non-strict. Invalid UTF-8 fails the connection
on the fragment that contains it (6.4.x). On 15 December 2026, the Linux64 Release build, on
Ubuntu 26.04 under WSL, gave the same result, with the same seven non-strict cases.

Non-strict means the client failed the connection correctly, but not as early as it could have.
In 3.2, 3.3, 4.1.3, 4.1.4, 4.2.3, 4.2.4 and 5.15, the server sends a valid message and an invalid
frame in one chunk. The reader fails the connection on the invalid frame before your code has
echoed the valid message, so that echo never goes out.

[CONTRIBUTING.md](CONTRIBUTING.md#autobahntestsuite) explains how to run the suite.

## Benchmarks

Take these numbers with a grain of salt: they are nice to look at, but no rights can be derived
from them.

They come from one machine (AMD Ryzen 7 7800X3D, 8 cores, 16 threads, 32 GB DDR5-4800,
Windows 11 Pro), one Win64 Release build, best of three runs, over loopback. The local test
server sends pre-built frames, so what is measured is the client's receive path: parsing,
unmasking, validation, inflating and handing messages through the queue. There is no real
network, no TLS and no work in the message handler.

Your own numbers will differ, and not only because of hardware. A different compiler version,
other units or libraries linked into the executable, or a change elsewhere in the code moves
where hot loops end up in memory, and code alignment alone can shift a tight loop by a noticeable
margin. The OS scheduler matters too: runs with 100-byte messages occasionally drop to 2-6M msg/s
when the consumer thread is descheduled and the queue fills. If throughput matters to you,
measure inside your own application.

| Messages | Poll | Dispatch thread |
|---|---|---|
| 5,000,000 x 16 B binary | 15.7M msg/s | 17.5M msg/s |
| 5,000,000 x 100 B binary | 15.0M msg/s (1.43 GB/s) | 15.0M msg/s (1.43 GB/s) |
| 5,000,000 x 100 B text, UTF-8 validated | 11.5M msg/s | 12.3M msg/s |
| 50,000 x 64 KB binary | 5.5 GB/s | 5.5 GB/s |
| 10,000 x 1 MB binary (queue of 256) | 4.7 GB/s | 4.3 GB/s |
| 200,000 x 1000 B permessage-deflate | 407k msg/s (388 MB/s inflated) | |

Every run also checks that all messages arrive, in order. To run the benchmark yourself, start
the EchoBench sample.

### Linux64

The Linux64 build is slower than the Win64 build of the same code. On 15 December 2026, EchoBench
ran three times on each, on the machine above, with Linux64 on Ubuntu 26.04 under WSL2; the table
shows the best run in poll mode:

| Messages | Win64 | Linux64 | Linux64 / Win64 |
|---|---|---|---|
| 5,000,000 x 16 B binary | 28.8M msg/s | 14.8M msg/s | 51% |
| 5,000,000 x 100 B binary | 20.3M msg/s | 12.6M msg/s | 62% |
| 5,000,000 x 100 B text, UTF-8 validated | 16.6M msg/s | 10.0M msg/s | 60% |
| 50,000 x 64 KB binary | 6.0 GB/s | 4.4 GB/s | 74% |
| 10,000 x 1 MB binary (queue of 256) | 4.3 GB/s | 3.9 GB/s | 90% |
| 200,000 x 1000 B permessage-deflate | 571k msg/s | 621k msg/s | 109% |

The difference is in the generated code, not in WSL or the socket layer. A test that feeds frames
from memory into the reader, without sockets or threads, took 49 ns per 16-byte message on
Linux64 and 25 ns on Win64. In the Linux64 code, locals and parameters stay on the stack instead
of in registers even with optimisation on, and none of the settings of the RAD Studio 13 (37.0)
compiler that were tried (`$O+`, `--inline:auto`, `--target-option`) changes that. Large copies and the zlib inflater run as library code, which
is why the gap shrinks for large messages and disappears for permessage-deflate. RAD Studio 13.2
moves the Linux64 compiler to LLVM 20 with more optimisation passes; it has not been tested with
this library yet.

## Not done yet

- No server yet. When one is added, the reader needs a role setting: it rejects masked frames as
  a client must (RFC 6455 5.1), and a server must do the opposite. The TLS session interface
  also needs a server-side counterpart to `Attach`.
- Linux64 is the only platform besides Windows. macOS would need its own platform unit (its
  sockets have no `MSG_NOSIGNAL`) and is neither built nor tested.
- The Linux64 build is slower than Win64 (see [Benchmarks](#linux64)), because of the code the
  RAD Studio 13 Linux compiler generates; RAD Studio 13.2 is untested.
- No HTTP or HTTPS proxy support: the client always connects to the server directly, so it
  cannot tunnel through a proxy with `CONNECT`.
- Redirects are not followed: a 3xx response to the handshake fails `Connect`.
- TLS has two options, `VerifyPeer` and `CaFile`. Client certificates and certificate pinning
  are not supported.
- No automatic reconnect; reconnect and session-resume logic belongs in the application.

## Contributing

Pull requests are welcome; [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build, test and
submit them. Report security issues privately as described in [SECURITY.md](SECURITY.md), not in
a public issue.

## Licence

WebSocket4D is released under the [MIT License](LICENSE). Two submodules are separate projects
under their own licences. TaurusTLS in `lib/taurustls` (modified BSD or MPL 1.1) is compiled into
programs that use the library; [Installation](#installation) says which notice a binary
distribution carries. Autobahn|Testsuite in `Tests/Autobahn/autobahn-testsuite` (Apache 2.0) is
used only to test the client and is not part of the library.
