unit DiscordHello.Heartbeat;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  WebSocket4D.Types,
  WebSocket4D.Client;

type
  /// Answers Discord heartbeats from the reader-thread hook, so a slow consumer
  /// can never delay them. Gateway logic stays in the application on purpose.
  TDiscordHeartbeat = class
  private const
    OpHeartbeat      = 1;
    OpHello          = 10;
    OpHeartbeatAck   = 11;
    KeyOp            = '"op":';
    KeySequence      = '"s":';
    KeyInterval      = '"heartbeat_interval":';
    HeartbeatNull    = '{"op":1,"d":null}';
    HeartbeatWithSeq = '{"op":1,"d":%d}';

  private
    FClient: TWebSocketClient;
    FSequence: Int64;
    FIntervalMs: Integer;
    FAckCount: Integer;
    FSentCount: Integer;
    FWakeUp: TEvent;
    FThread: TThread;
    FIsStopping: Boolean;

    procedure HandleReaderMessage(const Msg: TWsMessage);
    procedure StartBeating(const IntervalMs: Int64);
    procedure BeatLoop;
    procedure SendHeartbeat;

  public
    constructor Create(const Client: TWebSocketClient);
    destructor Destroy; override;

    procedure Stop;

    property IntervalMs: Integer read FIntervalMs;
    property AckCount: Integer read FAckCount;
    property SentCount: Integer read FSentCount;
    property Sequence: Int64 read FSequence;
  end;

implementation

uses
  DiscordHello.Scanner;

{ TDiscordHeartbeat }

constructor TDiscordHeartbeat.Create(const Client: TWebSocketClient);
begin
  inherited Create;
  FClient   := Client;
  FSequence := TDiscordScanner.NoValue;
  FWakeUp   := TEvent.Create(nil, False, False, '');
  FClient.OnReaderMessage := HandleReaderMessage;
end;

destructor TDiscordHeartbeat.Destroy;
begin
  Stop;
  FWakeUp.Free;
  inherited;
end;

procedure TDiscordHeartbeat.HandleReaderMessage(const Msg: TWsMessage);
begin
  const Op = TDiscordScanner.FindTopLevelInt(Msg.Payload, Msg.Len, KeyOp);
  const Seq = TDiscordScanner.FindTopLevelInt(Msg.Payload, Msg.Len, KeySequence);
  const HasSequence = (Seq <> TDiscordScanner.NoValue);
  if HasSequence then
  begin
    FSequence := Seq;
  end;

  case Op of
    OpHello        : StartBeating(TDiscordScanner.FindInt(Msg.Payload, Msg.Len, KeyInterval));
    OpHeartbeat    : FWakeUp.SetEvent;
    OpHeartbeatAck : AtomicIncrement(FAckCount);
  else
    Exit;
  end;
end;

procedure TDiscordHeartbeat.StartBeating(const IntervalMs: Int64);
begin
  const IsInvalid = (Assigned(FThread) or (IntervalMs <= 0));
  if IsInvalid then
    Exit;

  FIntervalMs := IntervalMs;
  FThread := TThread.CreateAnonymousThread(BeatLoop);
  FThread.FreeOnTerminate := False;
  FThread.Start;
end;

procedure TDiscordHeartbeat.BeatLoop;
begin
  var WaitMs := Cardinal(Random(FIntervalMs));
  while not FIsStopping do
  begin
    FWakeUp.WaitFor(WaitMs);
    const ShouldStop = (FIsStopping or not FClient.IsOpen);
    if ShouldStop then
      Break;
    SendHeartbeat;
    WaitMs := FIntervalMs;
  end;
end;

procedure TDiscordHeartbeat.SendHeartbeat;
begin
  const Seq = FSequence;
  const HasSequence = (Seq <> TDiscordScanner.NoValue);
  if HasSequence then
  begin
    const Payload = Format(HeartbeatWithSeq, [Seq]);
    FClient.SendText(Payload);
  end
  else
  begin
    FClient.SendText(HeartbeatNull);
  end;
  AtomicIncrement(FSentCount);
end;

procedure TDiscordHeartbeat.Stop;
begin
  FIsStopping := True;
  FWakeUp.SetEvent;
  if Assigned(FThread) then
  begin
    FThread.WaitFor;
    FreeAndNil(FThread);
  end;
end;

end.
