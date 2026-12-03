unit WebSocket4D.Client.Transport;

interface

uses
  System.SysUtils,
  System.SyncObjs,
  Winapi.Winsock2,
  IdGlobal,
  IdTCPClient,
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Session;

type
  /// Connects with Indy (DNS, connect timeout) and, for wss, the injected TLS
  /// session (handshake, certificate checks, SNI). After that the transport
  /// bypasses Indy and talks to the socket / TLS session directly so reads land
  /// in the caller's buffer without intermediate copies or allocations.
  ///
  /// Thread model: one reader thread calls Read, writers call Write serialised by
  /// the caller. OpenSSL objects are not thread-safe, so for TLS every session
  /// call runs under FSslLock on a non-blocking socket: the lock is never held
  /// while waiting for the network, so a reader never blocks a writer.
  /// Shutdown may also come from another thread during Connect: the TLS handshake
  /// starts only after the socket is published, so Shutdown can cut it off.
  TWsTransport = class
  private const
    SocketReceiveBuffer = 1024 * 1024;
    WriteRetryWaitMs    = 50;
    MillisecondsPerSec  = 1000;
    MicrosecondsPerMs   = 1000;

  private
    FClient: TIdTCPClient;
    FTls: IWsTlsSession;
    FSocket: TSocket;
    FSslLock: TCriticalSection;
    FIsShutdown: Boolean;

    class function IpVersionFor(const Host: string): TIdIPVersion; static;
    procedure DeferTls;
    procedure ConnectClient;
    procedure PublishSocket;
    procedure TuneSocket;
    procedure StartTls;
    procedure PrepareTlsIo;
    procedure SetNonBlocking(const IsNonBlocking: Boolean);
    procedure CheckSocketResult(const SocketResult: Integer; const Operation: string);
    function ReadPlain(const Buffer: PByte; const Count: Integer; const TimeoutMs: Integer): Integer;
    function ReadTls(const Buffer: PByte; const Count: Integer; const TimeoutMs: Integer): Integer;
    function ReadTlsOnce(const Buffer: PByte; const Count: Integer): TWsTlsIo;
    procedure WritePlain(const Buffer: PByte; const Count: Integer);
    procedure WriteTls(const Buffer: PByte; const Count: Integer);
    function WriteTlsOnce(const Buffer: PByte; const Count: Integer): TWsTlsIo;
    function WaitSocket(const IsForWrite: Boolean; const TimeoutMs: Integer): Boolean;
    procedure RaiseTlsError(const Io: TWsTlsIo; const Operation: string);

  public
    constructor Create;
    destructor Destroy; override;

    /// TlsSession = nil connects plain ws. TimeoutMs bounds the TCP connect and each
    /// read of the TLS handshake. Network and TLS handshake failures raise
    /// EWebSocketTransportError, with Indy's original exception as InnerException.
    procedure Connect(const Host: string;
                      const Port: Word;
                      const TimeoutMs: Integer;
                      const TlsSession: IWsTlsSession);
    function Read(const Buffer: PByte; const Count: Integer; const TimeoutMs: Integer): Integer;
    procedure Write(const Buffer: PByte; const Count: Integer);
    /// Unblocks a Read pending on another thread.
    procedure Shutdown;
    procedure Disconnect;
  end;

implementation

uses
  IdException,
  IdStack,
  IdSSL,
  WebSocket4D.IpAddress,
  WebSocket4D.Types,
  WebSocket4D.Exceptions;

const
  ConnectErrorMessage   = 'Cannot connect to %s:%d: %s';
  TlsHandshakeMessage   = 'TLS handshake with %s:%d failed: %s';
  ShutdownMessage       = 'Connection to %s:%d was shut down while connecting';
  NoSslHandlerMessage   = 'The TLS session must install a TIdSSLIOHandlerSocketBase on the client';
  SocketErrorMessage    = 'Socket %s failed with error %d';
  TlsErrorMessage       = 'TLS %s failed with SSL error %d';
  ConnectionLostMessage = 'Connection closed while writing';
  OperationRead         = 'read';
  OperationWrite        = 'write';
  OperationSelect       = 'select';
  OperationSetOption    = 'setsockopt';
  OperationIoctl        = 'ioctlsocket';
  ReadTimedOut          = -1;
  EndOfStream           = 0;

{ TWsTransport }

constructor TWsTransport.Create;
begin
  inherited Create;
  FSslLock := TCriticalSection.Create;
  FSocket  := INVALID_SOCKET;
end;

destructor TWsTransport.Destroy;
begin
  Disconnect;
  FClient.Free;
  FSslLock.Free;
  inherited;
end;

procedure TWsTransport.Connect(const Host: string;
                               const Port: Word;
                               const TimeoutMs: Integer;
                               const TlsSession: IWsTlsSession);
begin
  FClient := TIdTCPClient.Create(nil);
  FClient.Host           := Host;
  FClient.Port           := Port;
  FClient.ConnectTimeout := TimeoutMs;
  FClient.ReadTimeout    := TimeoutMs;
  const IsSecure = Assigned(TlsSession);
  if IsSecure then
  begin
    TlsSession.Attach(FClient, Host);
    DeferTls;
  end;
  FClient.IPVersion := IpVersionFor(Host);

  ConnectClient;
  PublishSocket;
  TuneSocket;
  if IsSecure then
  begin
    StartTls;
    FTls := TlsSession;
    PrepareTlsIo;
  end;
end;

procedure TWsTransport.DeferTls;
begin
  const IOHandler = FClient.IOHandler;
  const IsSslHandler = (IOHandler is TIdSSLIOHandlerSocketBase);
  if not IsSslHandler then
    raise EWebSocketError.Create(NoSslHandlerMessage);

  // With PassThrough set, Client.Connect only opens the TCP connection; StartTls runs the
  // handshake once the socket is published, where Shutdown can reach it.
  const SslHandler = TIdSSLIOHandlerSocketBase(IOHandler);
  SslHandler.PassThrough := True;
end;

class function TWsTransport.IpVersionFor(const Host: string): TIdIPVersion;
begin
  if TWsIpAddress.IsIpv6(Host) then
    Exit(Id_IPv6);
  if TWsIpAddress.IsIpv4(Host) then
    Exit(Id_IPv4);

  // Indy resolves a host name for one family only; prefer IPv4 and fall back to
  // IPv6 for hosts that only have an AAAA record.
  Result := Id_IPv4;
  try
    GStack.ResolveHost(Host, Id_IPv4);
  except
    on E: EIdException do
    begin
      Result := Id_IPv6;
    end;
  end;
end;

procedure TWsTransport.ConnectClient;
begin
  try
    FClient.Connect;
  except
    on E: EIdException do
    begin
      const Error = EWebSocketTransportError.CreateFmt(ConnectErrorMessage, [FClient.Host, FClient.Port, E.Message]);
      Exception.RaiseOuterException(Error);
    end;
  end;
end;

procedure TWsTransport.PublishSocket;
begin
  const SocketHandler = FClient.Socket;
  const Binding = SocketHandler.Binding;
  FSocket := Binding.Handle;
  // Memory ordering: pairs with the barrier in Shutdown. Either Shutdown sees the socket and
  // shuts it down, or this thread sees FIsShutdown; a store-load reorder could lose both.
  MemoryBarrier;
  if FIsShutdown then
    raise EWebSocketTransportError.CreateFmt(ShutdownMessage, [FClient.Host, FClient.Port]);
end;

procedure TWsTransport.TuneSocket;
begin
  var NoDelay: Integer := 1;
  const NoDelayResult = setsockopt(FSocket, IPPROTO_TCP, TCP_NODELAY, PAnsiChar(@NoDelay), SizeOf(NoDelay));
  CheckSocketResult(NoDelayResult, OperationSetOption);

  var ReceiveBuffer: Integer := SocketReceiveBuffer;
  const BufferResult = setsockopt(FSocket, SOL_SOCKET, SO_RCVBUF, PAnsiChar(@ReceiveBuffer), SizeOf(ReceiveBuffer));
  CheckSocketResult(BufferResult, OperationSetOption);
end;

procedure TWsTransport.StartTls;
begin
  const SslHandler = TIdSSLIOHandlerSocketBase(FClient.IOHandler);
  try
    SslHandler.PassThrough := False;
  except
    on E: EIdException do
    begin
      const Error = EWebSocketTransportError.CreateFmt(TlsHandshakeMessage, [FClient.Host, FClient.Port, E.Message]);
      Exception.RaiseOuterException(Error);
    end;
  end;
end;

procedure TWsTransport.PrepareTlsIo;
begin
  FTls.PrepareIo;
  SetNonBlocking(True);
end;

procedure TWsTransport.SetNonBlocking(const IsNonBlocking: Boolean);
begin
  var Mode: u_long := Ord(IsNonBlocking);
  const IoctlResult = ioctlsocket(FSocket, Integer(FIONBIO), Mode);
  CheckSocketResult(IoctlResult, OperationIoctl);
end;

procedure TWsTransport.CheckSocketResult(const SocketResult: Integer; const Operation: string);
begin
  const IsFailed = (SocketResult = SOCKET_ERROR);
  if IsFailed then
    raise EWebSocketTransportError.CreateFmt(SocketErrorMessage, [Operation, WSAGetLastError]);
end;

function TWsTransport.Read(const Buffer: PByte; const Count: Integer; const TimeoutMs: Integer): Integer;
begin
  if Assigned(FTls) then
  begin
    Result := ReadTls(Buffer, Count, TimeoutMs);
  end
  else
  begin
    Result := ReadPlain(Buffer, Count, TimeoutMs);
  end;
end;

function TWsTransport.ReadPlain(const Buffer: PByte; const Count: Integer; const TimeoutMs: Integer): Integer;
begin
  const HasTimeout = (TimeoutMs <> TWsLimits.WaitForever);
  const IsReady = (not HasTimeout or WaitSocket(False, TimeoutMs));
  if not IsReady then
    Exit(ReadTimedOut);

  Result := recv(FSocket, Buffer^, Count, 0);
  const IsFailed = (Result = SOCKET_ERROR);
  if IsFailed then
  begin
    if FIsShutdown then
      Exit(EndOfStream);
    raise EWebSocketTransportError.CreateFmt(SocketErrorMessage, [OperationRead, WSAGetLastError]);
  end;
end;

function TWsTransport.ReadTls(const Buffer: PByte; const Count: Integer; const TimeoutMs: Integer): Integer;
begin
  while True do
  begin
    const Io = ReadTlsOnce(Buffer, Count);
    case Io.Status of
      TWsTlsStatus.Data:
        Exit(Io.Bytes);
      TWsTlsStatus.WantRead:
        if not WaitSocket(False, TimeoutMs) then
          Exit(ReadTimedOut);
      TWsTlsStatus.WantWrite:
        WaitSocket(True, TimeoutMs);
      TWsTlsStatus.Closed:
        Exit(EndOfStream);
    else
      if FIsShutdown then
        Exit(EndOfStream);
      RaiseTlsError(Io, OperationRead);
    end;
  end;
end;

function TWsTransport.ReadTlsOnce(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  FSslLock.Enter;
  try
    Result := FTls.Read(Buffer, Count);
  finally
    FSslLock.Leave;
  end;
end;

procedure TWsTransport.Write(const Buffer: PByte; const Count: Integer);
begin
  if Assigned(FTls) then
  begin
    WriteTls(Buffer, Count);
  end
  else
  begin
    WritePlain(Buffer, Count);
  end;
end;

procedure TWsTransport.WritePlain(const Buffer: PByte; const Count: Integer);
begin
  var Position := Buffer;
  var Remaining := Count;
  while Remaining > 0 do
  begin
    const Sent = send(FSocket, Position^, Remaining, 0);
    CheckSocketResult(Sent, OperationWrite);
    Inc(Position, Sent);
    Dec(Remaining, Sent);
  end;
end;

procedure TWsTransport.WriteTls(const Buffer: PByte; const Count: Integer);
begin
  var Position := Buffer;
  var Remaining := Count;
  while Remaining > 0 do
  begin
    if FIsShutdown then
      raise EWebSocketTransportError.Create(ConnectionLostMessage);

    const Io = WriteTlsOnce(Position, Remaining);
    case Io.Status of
      TWsTlsStatus.Data:
        begin
          Inc(Position, Io.Bytes);
          Dec(Remaining, Io.Bytes);
        end;
      TWsTlsStatus.WantWrite:
        WaitSocket(True, WriteRetryWaitMs);
      TWsTlsStatus.WantRead:
        WaitSocket(False, WriteRetryWaitMs);
    else
      RaiseTlsError(Io, OperationWrite);
    end;
  end;
end;

function TWsTransport.WriteTlsOnce(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  FSslLock.Enter;
  try
    Result := FTls.Write(Buffer, Count);
  finally
    FSslLock.Leave;
  end;
end;

function TWsTransport.WaitSocket(const IsForWrite: Boolean; const TimeoutMs: Integer): Boolean;
begin
  var SocketSet: TFDSet;
  SocketSet.fd_count    := 1;
  SocketSet.fd_array[0] := FSocket;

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
  if IsForWrite then
  begin
    Ready := select(0, nil, @SocketSet, nil, TimeoutPtr);
  end
  else
  begin
    Ready := select(0, @SocketSet, nil, nil, TimeoutPtr);
  end;

  const IsFailed = (Ready = SOCKET_ERROR);
  if IsFailed then
  begin
    if FIsShutdown then
      Exit(True);
    raise EWebSocketTransportError.CreateFmt(SocketErrorMessage, [OperationSelect, WSAGetLastError]);
  end;
  Result := Ready > 0;
end;

procedure TWsTransport.RaiseTlsError(const Io: TWsTlsIo; const Operation: string);
begin
  raise EWebSocketTransportError.CreateFmt(TlsErrorMessage, [Operation, Io.ErrorCode]);
end;

procedure TWsTransport.Shutdown;
begin
  FIsShutdown := True;
  MemoryBarrier;
  const HasSocket = (FSocket <> INVALID_SOCKET);
  if HasSocket then
  begin
    Winapi.Winsock2.shutdown(FSocket, SD_BOTH);
  end;
end;

procedure TWsTransport.Disconnect;
begin
  if not Assigned(FClient) then
    Exit;

  FIsShutdown := True;
  FTls        := nil;
  FSocket     := INVALID_SOCKET;
  try
    FClient.Disconnect(False);
  except
    on E: EIdException do
      FClient.IOHandler.Close;
  end;
end;

end.
