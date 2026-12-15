unit WebSocket4D.Socket.Linux;

interface

uses
  WebSocket4D.Socket;

type
  /// POSIX sockets on Linux. Wait uses poll, because select cannot watch a descriptor
  /// numbered FD_SETSIZE (1024) or higher, which a busy process reaches easily. Send
  /// passes MSG_NOSIGNAL so a write to a closed connection fails with EPIPE instead of
  /// raising SIGPIPE, whose default action ends the process. Compile this unit for Linux
  /// targets only; TWsLinuxPlatform wraps handles with it.
  TWsLinuxSocket = class(TInterfacedObject, IWsSocket)
  private
    FHandle: Integer;

  public
    constructor Create(const Handle: TWsSocketHandle);

    function Receive(const Buffer: PByte; const Count: Integer): Integer;
    function Send(const Buffer: PByte; const Count: Integer): Integer;
    function Wait(const Direction: TWsSocketDirection; const TimeoutMs: Integer): Integer;
    function SetNoDelay: Integer;
    function SetReceiveBufferSize(const Size: Integer): Integer;
    function SetNonBlocking: Integer;
    procedure Shutdown;
    function LastError: Integer;
    procedure PrepareThread;
  end;

implementation

uses
  Posix.Base,
  Posix.Errno,
  Posix.Fcntl,
  Posix.NetinetIn,
  Posix.NetinetTCP,
  Posix.Signal,
  Posix.SysSocket,
  WebSocket4D.Types,
  WebSocket4D.Deadline;

type
  // poll.h; the RTL does not declare poll.
  TPollFd = record
    Descriptor: Integer;
    Events: Smallint;
    ReturnedEvents: Smallint;
  end;

const
  PollIn  = $0001;
  PollOut = $0004;
  NoFlags = 0;
  {$WARN SYMBOL_PLATFORM OFF}
  SendFlags = MSG_NOSIGNAL;
  {$WARN SYMBOL_PLATFORM ON}

function poll(var Descriptors: TPollFd; const Count: Cardinal; const TimeoutMs: Integer): Integer; cdecl;
  external libc name _PU + 'poll';

threadvar
  IsSigPipeBlocked: Boolean;

{ TWsLinuxSocket }

constructor TWsLinuxSocket.Create(const Handle: TWsSocketHandle);
begin
  inherited Create;
  FHandle := Integer(Handle);
end;

function TWsLinuxSocket.Receive(const Buffer: PByte; const Count: Integer): Integer;
begin
  repeat
    Result := Integer(Posix.SysSocket.recv(FHandle, Buffer^, Count, NoFlags));
  until (Result <> TWsSocketResult.Failed) or (errno <> EINTR);
end;

function TWsLinuxSocket.Send(const Buffer: PByte; const Count: Integer): Integer;
begin
  repeat
    Result := Integer(Posix.SysSocket.send(FHandle, Buffer^, Count, SendFlags));
  until (Result <> TWsSocketResult.Failed) or (errno <> EINTR);
end;

function TWsLinuxSocket.Wait(const Direction: TWsSocketDirection; const TimeoutMs: Integer): Integer;
begin
  var Descriptor: TPollFd;
  Descriptor.Descriptor := FHandle;
  Descriptor.Events     := PollIn;
  if Direction = TWsSocketDirection.Write then
  begin
    Descriptor.Events := PollOut;
  end;

  const HasTimeout = (TimeoutMs <> TWsLimits.WaitForever);
  const Deadline = TWsDeadline.Start(TimeoutMs);
  var RemainingMs := TimeoutMs;
  while True do
  begin
    Descriptor.ReturnedEvents := 0;
    const Ready = poll(Descriptor, 1, RemainingMs);
    const IsInterrupted = (Ready = TWsSocketResult.Failed) and (errno = EINTR);
    if not IsInterrupted then
    begin
      // Error and hang-up events also count as ready: the next call reports them.
      if Ready > 0 then
        Exit(TWsSocketResult.Ready);
      if Ready = 0 then
        Exit(TWsSocketResult.TimedOut);
      Exit(TWsSocketResult.Failed);
    end;

    if HasTimeout then
    begin
      RemainingMs := Deadline.RemainingMs;
    end;
  end;
end;

function TWsLinuxSocket.SetNoDelay: Integer;
begin
  var NoDelay: Integer := 1;
  Result := setsockopt(FHandle, IPPROTO_TCP, TCP_NODELAY, NoDelay, SizeOf(NoDelay));
end;

function TWsLinuxSocket.SetReceiveBufferSize(const Size: Integer): Integer;
begin
  var BufferSize := Size;
  Result := setsockopt(FHandle, SOL_SOCKET, SO_RCVBUF, BufferSize, SizeOf(BufferSize));
end;

function TWsLinuxSocket.SetNonBlocking: Integer;
begin
  const Flags = fcntl(FHandle, F_GETFL);
  if Flags = TWsSocketResult.Failed then
    Exit(TWsSocketResult.Failed);
  Result := fcntl(FHandle, F_SETFL, Flags or O_NONBLOCK);
end;

procedure TWsLinuxSocket.Shutdown;
begin
  Posix.SysSocket.shutdown(FHandle, SHUT_RDWR);
end;

function TWsLinuxSocket.LastError: Integer;
begin
  Result := errno;
end;

procedure TWsLinuxSocket.PrepareThread;
begin
  // OpenSSL writes to the socket with write(), which raises SIGPIPE on a closed
  // connection. Blocking it for the thread turns that into an EPIPE error, without
  // changing the signal disposition of the host process. A blocked SIGPIPE stays
  // pending for the thread and is never delivered while it remains blocked.
  if IsSigPipeBlocked then
    Exit;

  var SignalSet: sigset_t;
  sigemptyset(SignalSet);
  sigaddset(SignalSet, SIGPIPE);
  pthread_sigmask(SIG_BLOCK, @SignalSet, nil);
  IsSigPipeBlocked := True;
end;

end.
