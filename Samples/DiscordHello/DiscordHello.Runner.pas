unit DiscordHello.Runner;

interface

uses
  System.SysUtils,
  WebSocket4D.Types,
  WebSocket4D.SpscQueue,
  WebSocket4D.Client,
  DiscordHello.Heartbeat;

type
  TDiscordHelloRunner = class
  private const
    ZlibGatewayUrl = 'wss://gateway.discord.gg/?v=10&encoding=json&compress=zlib-stream';
    ZstdGatewayUrl = 'wss://gateway.discord.gg/?v=10&encoding=json&compress=zstd-stream';
    DefaultAcks    = 2;
    PollMs         = 250;
    MaxPrintLength = 300;
    IndySwitch     = 'indy';
    ZstdSwitch     = 'zstd';

  private
    FClient: TWebSocketClient;
    FHeartbeat: TDiscordHeartbeat;
    FCloseInfo: string;

    class function WantedAcks: Integer; static;
    class function CreateClient: TWebSocketClient; static;
    class function GatewayUrl: string; static;
    procedure Connect;
    procedure PumpUntilAcks(const Wanted: Integer);
    procedure PrintSummary;
    procedure PrintMessage(const Msg: TWsMessage);

  public
    class procedure Run; static;

    destructor Destroy; override;
  end;

implementation

uses
  WebSocket4D.Tls.Factory,
  WebSocket4D.Tls.TaurusTLS.Factory,
  WebSocket4D.Defaults;

const
  ConnectedFormat = 'Connected to %s';
  ClosedFormat    = 'closed: code=%d reason="%s" clean=%s';
  SummaryFormat   = 'Heartbeat interval %d ms, sent %d, acked %d, last seq %d';
  MessageFormat   = '[%s] %d bytes: %s';
  TruncatedFormat = '%s...';
  TimeFormat      = 'hh:nn:ss';

{ TDiscordHelloRunner }

class procedure TDiscordHelloRunner.Run;
begin
  const Runner = TDiscordHelloRunner.Create;
  try
    Runner.Connect;
    Runner.PumpUntilAcks(WantedAcks);
  finally
    Runner.Free;
  end;
end;

class function TDiscordHelloRunner.WantedAcks: Integer;
begin
  const Argument = ParamStr(1);
  Result := StrToIntDef(Argument, DefaultAcks);
end;

class function TDiscordHelloRunner.CreateClient: TWebSocketClient;
begin
  // -indy asks for the platform's default backend: Indy on Windows. Indy's backend exists
  // on Windows only, so on Linux the default is TaurusTLS and the switch changes nothing.
  const IsIndy = FindCmdLineSwitch(IndySwitch);
  if IsIndy then
    Exit(TWsDefaults.CreateClient);

  const TaurusFactory: IWsTlsFactory = TWsTaurusTlsFactory.Create;
  Result := TWsDefaults.CreateClient(TaurusFactory);
end;

class function TDiscordHelloRunner.GatewayUrl: string;
begin
  const IsZstd = FindCmdLineSwitch(ZstdSwitch);
  if IsZstd then
  begin
    Result := ZstdGatewayUrl;
  end
  else
  begin
    Result := ZlibGatewayUrl;
  end;
end;

destructor TDiscordHelloRunner.Destroy;
begin
  FHeartbeat.Free;
  FClient.Free;
  inherited;
end;

procedure TDiscordHelloRunner.Connect;
begin
  FClient := CreateClient;
  FClient.OnClose :=
    procedure(const Code: Word; const Reason: string; const WasClean: Boolean)
    begin
      const CleanText = BoolToStr(WasClean, True);
      FCloseInfo := Format(ClosedFormat, [Code, Reason, CleanText]);
    end;
  FHeartbeat := TDiscordHeartbeat.Create(FClient);
  const Url = GatewayUrl;
  FClient.Connect(Url);
  const ConnectedLine = Format(ConnectedFormat, [Url]);
  Writeln(ConnectedLine);
end;

procedure TDiscordHelloRunner.PumpUntilAcks(const Wanted: Integer);
begin
  while FClient.IsOpen and (FHeartbeat.AckCount < Wanted) do
  begin
    var Msg: TWsMessage;
    if FClient.WaitPeek(Msg, PollMs) then
    begin
      PrintMessage(Msg);
      FClient.Release;
    end;
  end;

  PrintSummary;
  FHeartbeat.Stop;
  FClient.Close;
  if not FCloseInfo.IsEmpty then
  begin
    Writeln(FCloseInfo);
  end;

  const HasAllAcks = (FHeartbeat.AckCount >= Wanted);
  if not HasAllAcks then
  begin
    ExitCode := 1;
  end;
end;

procedure TDiscordHelloRunner.PrintSummary;
begin
  const Summary = Format(SummaryFormat, [FHeartbeat.IntervalMs, FHeartbeat.SentCount, FHeartbeat.AckCount,
                                         FHeartbeat.Sequence]);
  Writeln(Summary);
end;

procedure TDiscordHelloRunner.PrintMessage(const Msg: TWsMessage);
begin
  var Text := Msg.AsString;
  const IsLong = (Text.Length > MaxPrintLength);
  if IsLong then
  begin
    const Head = Text.Substring(0, MaxPrintLength);
    Text := Format(TruncatedFormat, [Head]);
  end;

  const Timestamp = FormatDateTime(TimeFormat, Now);
  const Line = Format(MessageFormat, [Timestamp, Msg.Len, Text]);
  Writeln(Line);
end;

end.
