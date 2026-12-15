unit WebSocket4D.Tls.Indy;

interface

uses
  IdTCPClient,
  IdSSLOpenSSL,
  IdSSLOpenSSLHeaders,
  WebSocket4D.Socket,
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Session;

type
  /// TLS through Indy's bundled OpenSSL handler (libeay32.dll / ssleay32.dll,
  /// OpenSSL 1.0.2). Indy leaves out host name checks and the system root store;
  /// both are added here when VerifyPeer is set, through the functions
  /// TWsIndyLoader.Ensure binds before the session is created.
  TWsIndyTlsSession = class(TInterfacedObject, IWsTlsSession)
  private const
    LeafDepth      = 0;
    HostMatch      = 1;
    MaxChainLength = 10;

  private
    FOptions: TWsTlsOptions;
    FHost: UTF8String;
    FIsIpHost: Boolean;
    FHandler: TIdSSLIOHandlerSocketOpenSSL;
    FSsl: PSSL;
    FSocket: IWsSocket;

    procedure ConfigureVerification;
    procedure LoadRootStore(Sender: TIdSSLIOHandlerSocketOpenSSL);
    function VerifyPeer(Certificate: TIdX509; IsChainValid: Boolean; Depth, Error: Integer): Boolean;
    function IsHostMatch(const Certificate: TIdX509): Boolean;
    function ResultFor(const CallResult: Integer): TWsTlsIo;

  public
    constructor Create(const Options: TWsTlsOptions);

    procedure Attach(const Client: TIdTCPClient; const Host: string);
    procedure PrepareIo(const Socket: IWsSocket);
    function Read(const Buffer: PByte; const Count: Integer): TWsTlsIo;
    function Write(const Buffer: PByte; const Count: Integer): TWsTlsIo;
  end;

implementation

uses
  Winapi.Winsock2,
  WebSocket4D.IpAddress,
  WebSocket4D.Tls.Indy.Access,
  WebSocket4D.Tls.Indy.Loader,
  WebSocket4D.Tls.Indy.RootStore;

const
  DefaultCheckFlags = 0;

{ TWsIndyTlsSession }

constructor TWsIndyTlsSession.Create(const Options: TWsTlsOptions);
begin
  inherited Create;
  FOptions := Options;
end;

procedure TWsIndyTlsSession.Attach(const Client: TIdTCPClient; const Host: string);
begin
  FHost     := UTF8String(Host);
  FIsIpHost := TWsIpAddress.IsLiteral(Host);
  FHandler  := TIdSSLIOHandlerSocketOpenSSL.Create(Client);

  const SslOptions = FHandler.SSLOptions;
  SslOptions.Mode        := sslmClient;
  SslOptions.SSLVersions := [sslvTLSv1_2];
  ConfigureVerification;
  Client.IOHandler := FHandler;
end;

procedure TWsIndyTlsSession.ConfigureVerification;
begin
  const SslOptions = FHandler.SSLOptions;
  if FOptions.VerifyPeer then
  begin
    // Indy's VerifyDepth defaults to 0, which stops chain building at the leaf.
    SslOptions.VerifyMode    := [sslvrfPeer];
    SslOptions.VerifyDepth   := MaxChainLength;
    FHandler.OnBeforeConnect := LoadRootStore;
    FHandler.OnVerifyPeer    := VerifyPeer;
  end
  else
  begin
    SslOptions.VerifyMode := [];
  end;
end;

procedure TWsIndyTlsSession.LoadRootStore(Sender: TIdSSLIOHandlerSocketOpenSSL);
begin
  const Context = TIdSSLContextAccess(Sender.SSLContext);
  const ContextHandle = Context.ContextHandle;
  TWsIndyRootStore.LoadInto(ContextHandle);
end;

function TWsIndyTlsSession.VerifyPeer(Certificate: TIdX509; IsChainValid: Boolean; Depth, Error: Integer): Boolean;
begin
  const IsLeaf = (Depth = LeafDepth);
  if not (IsChainValid and IsLeaf) then
    Exit(IsChainValid);

  Result := IsHostMatch(Certificate);
end;

function TWsIndyTlsSession.IsHostMatch(const Certificate: TIdX509): Boolean;
begin
  var CheckResult: Integer;
  if FIsIpHost then
  begin
    const CheckIp = TWsIndyLoader.CheckIp;
    CheckResult := CheckIp(Certificate.Certificate, PAnsiChar(FHost), DefaultCheckFlags);
  end
  else
  begin
    const CheckHost = TWsIndyLoader.CheckHost;
    CheckResult := CheckHost(Certificate.Certificate, PAnsiChar(FHost), Length(FHost), DefaultCheckFlags, nil);
  end;
  Result := (CheckResult = HostMatch);
end;

procedure TWsIndyTlsSession.PrepareIo(const Socket: IWsSocket);
begin
  FSocket := Socket;
  const SslSocket = TIdSSLSocketAccess(FHandler.SSLSocket);
  FSsl := SslSocket.SslHandle;
  // Partial writes + moving buffer let the transport release its lock between
  // SSL_write retries (OpenSSL SSL_write man page, SSL_MODE_*).
  SSL_ctrl(FSsl, SSL_CTRL_MODE, SSL_MODE_ENABLE_PARTIAL_WRITE or SSL_MODE_ACCEPT_MOVING_WRITE_BUFFER, nil);
end;

function TWsIndyTlsSession.Read(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  ERR_clear_error;
  const ReadResult = SSL_read(FSsl, Buffer, Count);
  Result := ResultFor(ReadResult);
end;

function TWsIndyTlsSession.Write(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  ERR_clear_error;
  const WriteResult = SSL_write(FSsl, Buffer, Count);
  Result := ResultFor(WriteResult);
end;

function TWsIndyTlsSession.ResultFor(const CallResult: Integer): TWsTlsIo;
begin
  Result.Bytes     := 0;
  Result.ErrorCode := SSL_ERROR_NONE;
  const IsSuccess = (CallResult > 0);
  if IsSuccess then
  begin
    Result.Status := TWsTlsStatus.Data;
    Result.Bytes  := CallResult;
    Exit;
  end;

  Result.ErrorCode := SSL_get_error(FSsl, CallResult);
  // SSL_ERROR_ZERO_RETURN is a clean close_notify. SSL_ERROR_SYSCALL with no
  // socket error is a TCP FIN without close_notify, which servers commonly send.
  const IsCleanClose = (Result.ErrorCode = SSL_ERROR_ZERO_RETURN);
  const IsBareFin = ((Result.ErrorCode = SSL_ERROR_SYSCALL) and (FSocket.LastError = 0));
  case Result.ErrorCode of
    SSL_ERROR_WANT_READ  : Result.Status := TWsTlsStatus.WantRead;
    SSL_ERROR_WANT_WRITE : Result.Status := TWsTlsStatus.WantWrite;
  else
    if IsCleanClose or IsBareFin then
    begin
      Result.Status := TWsTlsStatus.Closed;
    end
    else
    begin
      Result.Status := TWsTlsStatus.Failed;
    end;
  end;
end;

end.
