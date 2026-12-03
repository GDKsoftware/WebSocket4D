unit WebSocket4D.Client.TestServer;

interface

uses
  IdContext,
  IdIOHandler,
  IdTCPServer,
  IdSSLOpenSSL;

type
  /// Answers the opening handshake and echoes frames. CreateSecure serves it over TLS with the
  /// given certificate and key files.
  TWsTestServer = class
  private
    FServer: TIdTCPServer;
    FPort: Word;
    FScheme: string;

    class function SelectedProtocolLine(const Offered: string): string; static;
    function NewTlsHandler(const CertFile: string; const KeyFile: string): TIdServerIOHandlerSSLOpenSSL;
    procedure Listen;
    procedure StartTls(Context: TIdContext);
    procedure HandleExecute(Context: TIdContext);
    procedure AcceptHandshake(const IO: TIdIOHandler);
    function EchoFrame(const IO: TIdIOHandler): Boolean;

  public
    constructor Create;
    constructor CreateSecure(const CertFile: string; const KeyFile: string);
    destructor Destroy; override;

    function Url: string;
  end;

implementation

uses
  System.SysUtils,
  IdGlobal,
  IdSSL,
  WebSocket4D.Types,
  WebSocket4D.Client.Handshake;

const
  LocalHost            = '127.0.0.1';
  AnyPort              = 0;
  UrlFormat            = '%s://%s:%d/';
  PlainScheme          = 'ws';
  SecureScheme         = 'wss';
  HeaderKeyPrefix      = 'Sec-WebSocket-Key:';
  HeaderProtocolPrefix = 'Sec-WebSocket-Protocol:';
  ProtocolLineFormat   = '%s %s'#13#10;
  ProtocolSeparator    = ',';
  ResponseFormat       = 'HTTP/1.1 101 Switching Protocols'#13#10 +
                         'Upgrade: websocket'#13#10 +
                         'Connection: Upgrade'#13#10 +
                         'Sec-WebSocket-Accept: %s'#13#10 +
                         '%s'#13#10;
  FinBit               = $80;
  OpcodeBits           = $0F;
  LengthBits           = $7F;
  HeadLen              = 2;
  MaskLen              = 4;
  MaxShortPayload      = 125;
  LongPayloadMessage   = 'The test server only echoes payloads of up to 125 bytes';

{ TWsTestServer }

class function TWsTestServer.SelectedProtocolLine(const Offered: string): string;
begin
  const TrimmedOffer = Offered.Trim;
  if TrimmedOffer.IsEmpty then
    Exit('');

  const Names = Offered.Split([ProtocolSeparator]);
  const FirstName = Names[0].Trim;
  Result := Format(ProtocolLineFormat, [HeaderProtocolPrefix, FirstName]);
end;

constructor TWsTestServer.Create;
begin
  inherited Create;
  FScheme := PlainScheme;
  FServer := TIdTCPServer.Create(nil);
  Listen;
end;

constructor TWsTestServer.CreateSecure(const CertFile: string; const KeyFile: string);
begin
  inherited Create;
  FScheme := SecureScheme;
  FServer := TIdTCPServer.Create(nil);
  FServer.IOHandler := NewTlsHandler(CertFile, KeyFile);
  FServer.OnConnect := StartTls;
  Listen;
end;

destructor TWsTestServer.Destroy;
begin
  FServer.Active := False;
  FServer.Free;
  inherited;
end;

function TWsTestServer.NewTlsHandler(const CertFile: string; const KeyFile: string): TIdServerIOHandlerSSLOpenSSL;
begin
  Result := TIdServerIOHandlerSSLOpenSSL.Create(FServer);
  const SslOptions = Result.SSLOptions;
  SslOptions.Mode        := sslmServer;
  SslOptions.SSLVersions := [sslvTLSv1_2];
  SslOptions.CertFile    := CertFile;
  SslOptions.KeyFile     := KeyFile;
end;

procedure TWsTestServer.Listen;
begin
  const Binding = FServer.Bindings.Add;
  Binding.IP        := LocalHost;
  Binding.Port      := AnyPort;
  FServer.OnExecute := HandleExecute;
  FServer.Active    := True;
  FPort             := Binding.Port;
end;

function TWsTestServer.Url: string;
begin
  Result := Format(UrlFormat, [FScheme, LocalHost, FPort]);
end;

procedure TWsTestServer.StartTls(Context: TIdContext);
begin
  const Connection = Context.Connection;
  const SslHandler = Connection.IOHandler as TIdSSLIOHandlerSocketBase;
  SslHandler.PassThrough := False;
end;

procedure TWsTestServer.HandleExecute(Context: TIdContext);
begin
  const IO = Context.Connection.IOHandler;
  AcceptHandshake(IO);
  var IsOpen := True;
  while IsOpen do
  begin
    IsOpen := EchoFrame(IO);
  end;
  Context.Connection.Disconnect;
end;

procedure TWsTestServer.AcceptHandshake(const IO: TIdIOHandler);
begin
  var Key := '';
  var Offered := '';
  var Line := IO.ReadLn;
  while not Line.IsEmpty do
  begin
    const IsKeyHeader = Line.StartsWith(HeaderKeyPrefix, True);
    const IsProtocolHeader = Line.StartsWith(HeaderProtocolPrefix, True);
    if IsKeyHeader then
    begin
      const RawKey = Line.Substring(HeaderKeyPrefix.Length);
      Key := RawKey.Trim;
    end
    else if IsProtocolHeader then
    begin
      Offered := Line.Substring(HeaderProtocolPrefix.Length);
    end;
    Line := IO.ReadLn;
  end;

  const AcceptKey = TWsHandshake.AcceptFor(Key);
  const ProtocolLine = SelectedProtocolLine(Offered);
  const Response = Format(ResponseFormat, [AcceptKey, ProtocolLine]);
  IO.Write(Response, IndyTextEncoding_ASCII);
end;

function TWsTestServer.EchoFrame(const IO: TIdIOHandler): Boolean;
begin
  var Head: TIdBytes;
  IO.ReadBytes(Head, HeadLen, False);
  const Opcode = Head[0] and OpcodeBits;
  const Len = Head[1] and LengthBits;
  const IsLongPayload = (Len > MaxShortPayload);
  if IsLongPayload then
    raise ENotSupportedException.Create(LongPayloadMessage);

  var Mask: TIdBytes;
  IO.ReadBytes(Mask, MaskLen, False);
  var Payload: TIdBytes;
  IO.ReadBytes(Payload, Len, False);
  for var Index := 0 to Len - 1 do
  begin
    Payload[Index] := Payload[Index] xor Mask[Index mod MaskLen];
  end;

  const Header: TIdBytes = [Byte(FinBit or Opcode), Byte(Len)];
  const Frame = Header + Payload;
  IO.Write(Frame);
  const IsClose = (TWsOpcode(Opcode) = TWsOpcode.Close);
  Result := not IsClose;
end;

end.
