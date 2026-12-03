# How WebSocket4D works

This page shows the main types and how a connection is opened, how messages are received and how
frames are sent. It is for contributors and for readers who want to know what happens under the
API; to use the library, the [README](../README.md) is enough.

WebSocket4D keeps a connection on three threads at most: your thread, one reader thread per
connection, and an optional dispatch thread. After the handshake, the client stops using Indy's
buffered I/O and reads and writes the socket (or the TLS session) directly, so a received frame
lands in its queue slot without intermediate copies.

The diagrams use Mermaid, which GitHub renders, in the GDK colours: navy boxes, green connectors.

## Types

The folders in `Source/` are layers: `Core` uses only the RTL, `Tls` uses Core, the TLS backends
use Core and Tls, and `Client` may use all of them.

```mermaid
%%{init: {"theme": "base", "themeVariables": {"primaryColor": "#002151", "primaryTextColor": "#ffffff", "primaryBorderColor": "#65BA13", "lineColor": "#65BA13", "secondaryColor": "#1A4A86", "tertiaryColor": "#E3EBF5", "classText": "#ffffff", "textColor": "#708096"}}}%%
classDiagram
  direction TB

  class TWebSocketClient {
    +Connect(Url)
    +SendText(Text)
    +SendBinary(Bytes)
    +WaitPeek(Msg, TimeoutMs) Boolean
    +Release()
    +Close(Code, Reason)
    +OnMessage
    +OnReaderMessage
  }
  class TWsTransport {
    +Connect(Host, Port, TimeoutMs, TlsSession)
    +Read(Buffer, Count, TimeoutMs) Integer
    +Write(Buffer, Count)
    +Shutdown()
  }
  class TWsHandshake {
    +BuildRequest() TBytes
    +ParseResponse(Head) TWsHandshakeResponse
  }

  class TWsFrameReader {
    +Feed(Source, Count)
    +OnControl
    +OnMessage
  }
  class TWsSpscQueue {
    +TryAcquire(Slot) Boolean
    +Publish()
    +WaitPeek(Msg, TimeoutMs) Boolean
    +Release()
  }
  class TWsInflater
  class TWsZstdInflater
  class TWsZstdLoader {
    +Ensure()
    +LibraryFolder
  }
  class TWsDeflater

  class IWsTlsFactory {
    <<interface>>
    +CreateSession(Options) IWsTlsSession
  }
  class IWsTlsSession {
    <<interface>>
    +Attach(Client, Host)
    +PrepareIo()
    +Read(Buffer, Count) TWsTlsIo
    +Write(Buffer, Count) TWsTlsIo
  }
  class TWsIndyTlsFactory
  class TWsIndyTlsSession
  class TWsTaurusTlsFactory
  class TWsTaurusTlsSession

  TWebSocketClient --> IWsTlsFactory : new session per Connect
  TWebSocketClient *-- TWsTransport
  TWebSocketClient *-- TWsFrameReader
  TWebSocketClient *-- TWsSpscQueue
  TWebSocketClient *-- TWsDeflater
  TWebSocketClient ..> TWsHandshake : upgrade
  TWsTransport o-- IWsTlsSession : wss only
  IWsTlsFactory ..> IWsTlsSession : creates
  TWsFrameReader --> TWsSpscQueue : fills slots
  TWsFrameReader *-- TWsInflater
  TWsFrameReader *-- TWsZstdInflater : compress=zstd-stream
  TWsZstdInflater ..> TWsZstdLoader : libzstd.dll
  TWebSocketClient ..> TWsZstdLoader : Ensure before connecting
  TWsIndyTlsFactory ..|> IWsTlsFactory
  TWsTaurusTlsFactory ..|> IWsTlsFactory
  TWsIndyTlsSession ..|> IWsTlsSession
  TWsTaurusTlsSession ..|> IWsTlsSession
```

`TWsIndyTlsFactory` is the default, used by the parameterless constructor.
`TWsTaurusTlsFactory` is only compiled in when a project adds `Source/Tls/TaurusTLS` and passes
it to `TWebSocketClient.Create(TlsFactory)`.

## Connecting

```mermaid
%%{init: {"theme": "base", "themeVariables": {"actorBkg": "#002151", "actorTextColor": "#ffffff", "actorBorder": "#65BA13", "actorLineColor": "#708096", "signalColor": "#65BA13", "signalTextColor": "#708096", "noteBkgColor": "#E3EBF5", "noteTextColor": "#0F1C2E", "noteBorderColor": "#1A4A86", "activationBkgColor": "#65BA13"}}}%%
sequenceDiagram
  participant App
  participant Client as TWebSocketClient
  participant Factory as IWsTlsFactory
  participant Transport as TWsTransport
  participant Session as IWsTlsSession
  participant Server

  App->>Client: Connect('wss://...')
  Note over Client: zstd-stream only: TWsZstdLoader.Ensure checks libzstd.dll
  Client->>Factory: CreateSession(TlsOptions)
  Note over Factory: loader Ensure: DLLs and functions present
  Factory-->>Client: fresh session
  Note over Client: HandshakeTimeout starts; a watchdog calls Transport.Shutdown when it passes
  Client->>Transport: Connect(Host, Port, Timeout, Session)
  Transport->>Session: Attach(TIdTCPClient, Host)
  Transport->>Server: TCP connect (Indy, PassThrough)
  Transport->>Server: TLS handshake (PassThrough off)
  Transport->>Session: PrepareIo
  Note over Transport: socket switches to non-blocking
  Client->>Transport: Write(HTTP upgrade request)
  Server-->>Client: 101 Switching Protocols
  Note over Client: negotiate permessage-deflate, configure reader
  Client->>Client: start reader thread (and dispatch thread)
  Client-->>App: OnOpen
```

For `ws://`, the factory is not asked and the transport gets no session: reads and writes go
straight to `recv` and `send`.

Each backend has one loader (`TWsIndyLoader`, `TWsTaurusLoader`) that the factory calls before it
creates a session. The loader is the only place that raises `EWebSocketTlsLibraryError`: missing
DLLs, an unsupported version and missing functions all fail there, before any network I/O. The
session, the root store and the reader thread can therefore assume that every OpenSSL function
they call exists. `TWsZstdLoader` does the same for `libzstd.dll` and raises
`EWebSocketCompressionLibraryError`; `Connect` calls it before it connects when zstd-stream is
used.

## Receiving

One reader thread owns the socket's read side. Each message gets a slot in a lock-free
single-producer/single-consumer ring; the slot keeps its buffer for reuse, so a steady stream
allocates nothing.

```mermaid
%%{init: {"theme": "base", "themeVariables": {"actorBkg": "#002151", "actorTextColor": "#ffffff", "actorBorder": "#65BA13", "actorLineColor": "#708096", "signalColor": "#65BA13", "signalTextColor": "#708096", "noteBkgColor": "#E3EBF5", "noteTextColor": "#0F1C2E", "noteBorderColor": "#1A4A86", "loopTextColor": "#708096", "labelBoxBkgColor": "#002151", "labelBoxBorderColor": "#65BA13", "labelTextColor": "#ffffff"}}}%%
sequenceDiagram
  participant Server
  participant Transport as TWsTransport
  participant RT as Reader thread
  participant Reader as TWsFrameReader
  participant Queue as TWsSpscQueue
  participant App as Your thread or dispatch thread

  loop until the connection closes
    RT->>Transport: Read(Buffer, Capacity)
    Transport->>Server: SSL_read or recv
    Transport-->>RT: bytes
    RT->>Reader: Feed(Buffer, Count)
    Reader->>Queue: TryAcquire slot, append payload
    Note over Reader: inflate if compressed, check UTF-8 for text
    Reader-->>App: OnReaderMessage (optional, on the reader thread)
    Reader->>Queue: Publish
  end
  App->>Queue: WaitPeek(Msg) or OnMessage
  App->>Queue: Release
```

Ping, Pong and Close frames do not go through the queue: the reader hands them to the client
on the reader thread, which answers a Ping with a Pong right away.

When the ring is full, the reader waits for a free slot instead of dropping a message, so TCP
flow control slows the server down.

## Sending

`SendText`, `SendBinary` and `Ping` may be called from any thread. A lock serialises frames. For
TLS, the transport takes a second, short lock around each `SSL_write`, never while waiting for
the network, so a pending read never blocks a write.

```mermaid
%%{init: {"theme": "base", "themeVariables": {"actorBkg": "#002151", "actorTextColor": "#ffffff", "actorBorder": "#65BA13", "actorLineColor": "#708096", "signalColor": "#65BA13", "signalTextColor": "#708096", "noteBkgColor": "#E3EBF5", "noteTextColor": "#0F1C2E", "noteBorderColor": "#1A4A86"}}}%%
sequenceDiagram
  participant App as Any thread
  participant Client as TWebSocketClient
  participant Transport as TWsTransport
  participant Server

  App->>Client: SendText / SendBinary / Ping
  Note over Client: send lock held for the whole frame
  Client->>Client: deflate (if negotiated and large enough)
  Client->>Client: encode header, copy payload masked with a fresh key
  Client->>Transport: Write(Frame)
  Transport->>Server: SSL_write or send
```
