unit WebSocket4D.Socket;

{$SCOPEDENUMS ON}

interface

type
  /// A connected stream socket handle: a Winsock SOCKET or a POSIX file descriptor.
  TWsSocketHandle = NativeInt;

  TWsSocketDirection = (Read, Write);

  TWsSocketResult = record
  public const
    /// Returned by every IWsSocket call that fails; IWsSocket.LastError holds the reason.
    Failed   = -1;
    /// Returned by Wait when the timeout runs out.
    TimedOut = 0;
    /// Returned by Wait when the socket is ready.
    Ready    = 1;
  end;

  /// The operating system calls the transport makes on a connected socket. Calls return
  /// the system call's own result (TWsSocketResult.Failed on error) and never raise, so
  /// the transport decides what a failure means, for example during a shutdown race.
  /// Implementations must not lock: the reader thread and a writer use one socket at once.
  IWsSocket = interface
    ['{3E0F8A51-6B2C-4D97-9C14-7A5E2B8D0F63}']
    /// Bytes received, 0 at end of stream.
    function Receive(const Buffer: PByte; const Count: Integer): Integer;
    /// Bytes sent; may be fewer than Count.
    function Send(const Buffer: PByte; const Count: Integer): Integer;
    /// TWsSocketResult.Ready, TimedOut or Failed. TimeoutMs = TWsLimits.WaitForever waits
    /// without a limit.
    function Wait(const Direction: TWsSocketDirection; const TimeoutMs: Integer): Integer;
    function SetNoDelay: Integer;
    function SetReceiveBufferSize(const Size: Integer): Integer;
    function SetNonBlocking: Integer;
    /// Shuts down both directions, which wakes a Receive or Wait on another thread.
    procedure Shutdown;
    /// The error code of the last failed call on this thread.
    function LastError: Integer;
    /// Called on every thread before it reads or writes through a TLS session, which
    /// writes to the socket itself. On POSIX this blocks SIGPIPE for the thread.
    procedure PrepareThread;
  end;

  /// Wraps the handle of a connection the transport has opened. IWsPlatform extends
  /// it; the transport needs only this part.
  IWsSocketFactory = interface
    ['{8D4B2C70-1F9E-4A36-B5D8-0C6E3A7F9B12}']
    function Wrap(const Handle: TWsSocketHandle): IWsSocket;
  end;

implementation

end.
