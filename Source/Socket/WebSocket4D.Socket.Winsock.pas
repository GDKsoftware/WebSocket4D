unit WebSocket4D.Socket.Winsock;

interface

uses
  Winapi.Winsock2,
  WebSocket4D.Socket;

type
  /// Winsock. Wait uses select, which on Windows has no limit on the handle value.
  /// Compile this unit for Windows targets only; TWsWindowsPlatform wraps handles with it.
  TWsWinsockSocket = class(TInterfacedObject, IWsSocket)
  private const
    MillisecondsPerSec = 1000;
    MicrosecondsPerMs  = 1000;

  private
    FHandle: TSocket;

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
  WebSocket4D.Types;

{ TWsWinsockSocket }

constructor TWsWinsockSocket.Create(const Handle: TWsSocketHandle);
begin
  inherited Create;
  FHandle := TSocket(Handle);
end;

function TWsWinsockSocket.Receive(const Buffer: PByte; const Count: Integer): Integer;
begin
  Result := Winapi.Winsock2.recv(FHandle, Buffer^, Count, 0);
end;

function TWsWinsockSocket.Send(const Buffer: PByte; const Count: Integer): Integer;
begin
  Result := Winapi.Winsock2.send(FHandle, Buffer^, Count, 0);
end;

function TWsWinsockSocket.Wait(const Direction: TWsSocketDirection; const TimeoutMs: Integer): Integer;
begin
  var SocketSet: TFDSet;
  SocketSet.fd_count    := 1;
  SocketSet.fd_array[0] := FHandle;

  var Timeout: TTimeVal;
  var TimeoutPtr: PTimeVal := nil;
  const HasTimeout = (TimeoutMs <> TWsLimits.WaitForever);
  if HasTimeout then
  begin
    Timeout.tv_sec  := TimeoutMs div MillisecondsPerSec;
    Timeout.tv_usec := (TimeoutMs mod MillisecondsPerSec) * MicrosecondsPerMs;
    TimeoutPtr      := @Timeout;
  end;

  var Ready: Integer;
  if Direction = TWsSocketDirection.Write then
  begin
    Ready := select(0, nil, @SocketSet, nil, TimeoutPtr);
  end
  else
  begin
    Ready := select(0, @SocketSet, nil, nil, TimeoutPtr);
  end;

  const IsFailed = (Ready = SOCKET_ERROR);
  if IsFailed then
    Exit(TWsSocketResult.Failed);
  if Ready > 0 then
    Exit(TWsSocketResult.Ready);
  Result := TWsSocketResult.TimedOut;
end;

function TWsWinsockSocket.SetNoDelay: Integer;
begin
  var NoDelay: Integer := 1;
  Result := setsockopt(FHandle, IPPROTO_TCP, TCP_NODELAY, PAnsiChar(@NoDelay), SizeOf(NoDelay));
end;

function TWsWinsockSocket.SetReceiveBufferSize(const Size: Integer): Integer;
begin
  var BufferSize := Size;
  Result := setsockopt(FHandle, SOL_SOCKET, SO_RCVBUF, PAnsiChar(@BufferSize), SizeOf(BufferSize));
end;

function TWsWinsockSocket.SetNonBlocking: Integer;
begin
  var Mode: u_long := 1;
  Result := ioctlsocket(FHandle, Integer(FIONBIO), Mode);
end;

procedure TWsWinsockSocket.Shutdown;
begin
  Winapi.Winsock2.shutdown(FHandle, SD_BOTH);
end;

function TWsWinsockSocket.LastError: Integer;
begin
  Result := WSAGetLastError;
end;

procedure TWsWinsockSocket.PrepareThread;
begin
  // Winsock raises no signal for a write to a closed connection.
end;

end.
