unit WebSocket4D.Tls.TaurusTLS;

interface

uses
  IdTCPClient,
  TaurusTLS,
  TaurusTLSHeaders_types,
  WebSocket4D.Socket,
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Session;

type
  /// TLS through TaurusTLS and OpenSSL 3. TaurusTLS loads the OpenSSL library
  /// process-wide; set GetOpenSSLLoader.OpenSSLPath once at startup if the
  /// libraries are not next to the exe (Windows) or on the linker path (Linux).
  /// With VerifyPeer on, the chain is checked against the system's root certificates,
  /// or against TWsTlsOptions.CaFile alone when that is set.
  TWsTaurusTlsSession = class(TInterfacedObject, IWsTlsSession)
  private
    FOptions: TWsTlsOptions;
    FHandler: TTaurusTLSIOHandlerSocket;
    FSsl: PSSL;
    FSocket: IWsSocket;

    procedure ConfigureVerification(const SslOptions: TTaurusTLSOptions);
    procedure TrustRootCertificates(const SslOptions: TTaurusTLSOptions);
    function ResultFor(const CallResult: Integer; const Bytes: NativeUInt): TWsTlsIo;

  public
    constructor Create(const Options: TWsTlsOptions);

    procedure Attach(const Client: TIdTCPClient; const Host: string);
    procedure PrepareIo(const Socket: IWsSocket);
    function Read(const Buffer: PByte; const Count: Integer): TWsTlsIo;
    function Write(const Buffer: PByte; const Count: Integer): TWsTlsIo;
  end;

implementation

uses
  System.SysUtils,
  IdCTypes,
  TaurusTLSHeaders_ssl,
  TaurusTLSHeaders_err;

{ TWsTaurusTlsSession }

constructor TWsTaurusTlsSession.Create(const Options: TWsTlsOptions);
begin
  inherited Create;
  FOptions := Options;
end;

procedure TWsTaurusTlsSession.Attach(const Client: TIdTCPClient; const Host: string);
begin
  FHandler := TTaurusTLSIOHandlerSocket.Create(Client);

  const SslOptions = FHandler.SSLOptions;
  SslOptions.MinTLSVersion := TLSv1_2;
  ConfigureVerification(SslOptions);
  Client.IOHandler := FHandler;
end;

procedure TWsTaurusTlsSession.ConfigureVerification(const SslOptions: TTaurusTLSOptions);
begin
  if FOptions.VerifyPeer then
  begin
    SslOptions.VerifyMode     := [sslvrfPeer];
    SslOptions.VerifyHostname := True;
    TrustRootCertificates(SslOptions);
  end
  else
  begin
    SslOptions.VerifyMode     := [];
    SslOptions.VerifyHostname := False;
  end;
end;

procedure TWsTaurusTlsSession.TrustRootCertificates(const SslOptions: TTaurusTLSOptions);
begin
  const CaFile = FOptions.CaFile;
  const UsesSystemRoots = CaFile.Trim.IsEmpty;
  SslOptions.UseSystemRootCACertificateStore := UsesSystemRoots;
  if not UsesSystemRoots then
  begin
    const Certificates = FHandler.ClientCert;
    Certificates.RootKey := CaFile;
  end;
end;

procedure TWsTaurusTlsSession.PrepareIo(const Socket: IWsSocket);
begin
  FSocket := Socket;
  const SslSocket = FHandler.SSLSocket;
  FSsl := SslSocket.SSL;
  // Partial writes + moving buffer let the transport release its lock between
  // SSL_write_ex retries (OpenSSL SSL_write man page, SSL_MODE_*).
  SSL_set_mode(FSsl, SSL_MODE_ENABLE_PARTIAL_WRITE or SSL_MODE_ACCEPT_MOVING_WRITE_BUFFER);
end;

function TWsTaurusTlsSession.Read(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  var BytesRead: TIdC_SIZET := 0;
  ERR_clear_error;
  const ReadResult = SSL_read_ex(FSsl, Buffer^, Count, BytesRead);
  Result := ResultFor(ReadResult, BytesRead);
end;

function TWsTaurusTlsSession.Write(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  var Written: TIdC_SIZET := 0;
  ERR_clear_error;
  const WriteResult = SSL_write_ex(FSsl, Buffer^, Count, Written);
  Result := ResultFor(WriteResult, Written);
end;

function TWsTaurusTlsSession.ResultFor(const CallResult: Integer; const Bytes: NativeUInt): TWsTlsIo;
begin
  Result.Bytes     := Integer(Bytes);
  Result.ErrorCode := SSL_ERROR_NONE;
  const IsSuccess = (CallResult > 0);
  if IsSuccess then
  begin
    Result.Status := TWsTlsStatus.Data;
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
