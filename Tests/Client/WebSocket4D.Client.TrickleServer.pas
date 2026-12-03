unit WebSocket4D.Client.TrickleServer;

interface

uses
  System.SysUtils,
  IdContext,
  IdTCPServer;

type
  /// A server that never answers in time: after accepting a connection it sends Payload one byte
  /// at a time, IntervalMs apart, and ignores what the client sends. Each byte arrives well within
  /// any per-read timeout, so only a deadline for the whole handshake can stop the client.
  TWsTrickleServer = class
  private
    FServer: TIdTCPServer;
    FPort: Word;
    FPayload: TBytes;
    FIntervalMs: Integer;

    procedure HandleExecute(Context: TIdContext);

  public
    /// A plain HTTP 101 status line followed by an endless header.
    class function UpgradeResponse: TBytes; static;
    /// A TLS handshake record header announcing 16384 bytes, followed by only 200 of them, so the
    /// record never completes.
    class function TlsRecord: TBytes; static;

    constructor Create(const Payload: TBytes; const IntervalMs: Integer);
    destructor Destroy; override;

    function Url(const Scheme: string): string;
  end;

implementation

uses
  System.Classes;

const
  LocalHost        = '127.0.0.1';
  AnyPort          = 0;
  UrlFormat        = '%s://%s:%d/';
  StatusLine       = 'HTTP/1.1 101 Switching Protocols'#13#10'X-Padding: ';
  PaddingChar      = 'a';
  PaddingLength    = 200;
  TlsRecordLength  = 200;
  TlsRecordHeader: array[0..4] of Byte = ($16, $03, $03, $40, $00);

{ TWsTrickleServer }

class function TWsTrickleServer.UpgradeResponse: TBytes;
begin
  const Padding = StringOfChar(PaddingChar, PaddingLength);
  const Response = Format('%s%s', [StatusLine, Padding]);
  Result := TEncoding.ASCII.GetBytes(Response);
end;

class function TWsTrickleServer.TlsRecord: TBytes;
begin
  SetLength(Result, Length(TlsRecordHeader) + TlsRecordLength);
  FillChar(Result[0], Length(Result), 0);
  Move(TlsRecordHeader[0], Result[0], Length(TlsRecordHeader));
end;

constructor TWsTrickleServer.Create(const Payload: TBytes; const IntervalMs: Integer);
begin
  inherited Create;
  FPayload    := Payload;
  FIntervalMs := IntervalMs;
  FServer     := TIdTCPServer.Create(nil);
  const Binding = FServer.Bindings.Add;
  Binding.IP        := LocalHost;
  Binding.Port      := AnyPort;
  FServer.OnExecute := HandleExecute;
  FServer.Active    := True;
  FPort             := Binding.Port;
end;

destructor TWsTrickleServer.Destroy;
begin
  FServer.Active := False;
  FServer.Free;
  inherited;
end;

function TWsTrickleServer.Url(const Scheme: string): string;
begin
  Result := Format(UrlFormat, [Scheme, LocalHost, FPort]);
end;

procedure TWsTrickleServer.HandleExecute(Context: TIdContext);
begin
  const IO = Context.Connection.IOHandler;
  for var Value in FPayload do
  begin
    IO.Write(Value);
    TThread.Sleep(FIntervalMs);
  end;
  Context.Connection.Disconnect;
end;

end.
