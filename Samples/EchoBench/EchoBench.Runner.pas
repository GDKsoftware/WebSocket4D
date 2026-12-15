unit EchoBench.Runner;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Diagnostics,
  WebSocket4D.Types,
  WebSocket4D.SpscQueue,
  WebSocket4D.Client,
  EchoBench.Server,
  EchoBench.Runner.Types;

type
  TBenchRunner = class
  private const
    Port          = 9123;
    WaitMs        = 5000;
    BenchWaitMs   = 120000;
    BenchUrl      = 'ws://127.0.0.1:9123/bench';
    LargeEchoSize = 70000;
    EchoSample    = 'hello w'#$00F6'rld '#$2713;
    Alphabet      = 'abcdefghijklmnopqrstuvwxyz';
    PingSample    = 'abc';
    TimeoutText   = '<timeout>';
    DeflateCount  = 3;
    DeflateSize   = 500;
    LongTextSize  = 1000;
    BytesPerMb    = 1024 * 1024;
    BitsPerSeqByte = 7;
    LargeMessageSize = 65536;
    LargeMessageQueue = 256;

  private
    FFailures: Integer;

    class procedure Serve; static;
    class function DecodeSeq(const Msg: TWsMessage; const IsText: Boolean): Integer; static;
    procedure RunFunctionalChecks;
    procedure CheckEchoText(const Client: TWebSocketClient);
    procedure CheckEchoBinary(const Client: TWebSocketClient);
    procedure CheckFragmented(const Client: TWebSocketClient);
    procedure CheckServerPing(const Client: TWebSocketClient);
    procedure CheckClientPing(const Client: TWebSocketClient);
    procedure CheckServerClose;
    procedure CheckDeflate;
    procedure CheckDeflateStream(const Client: TWebSocketClient);
    procedure CheckDeflateEcho(const Client: TWebSocketClient);
    function NextText(const Client: TWebSocketClient): string;
    procedure Expect(const Name: string; const Condition: Boolean; const Detail: string = '');

    procedure RunBenchmarks;
    procedure RunCase(const BenchCase: TBenchCase);
    function MeasureCase(const Client: TWebSocketClient; const BenchCase: TBenchCase): TBenchResult;
    procedure ReportCase(const BenchCase: TBenchCase; const BenchResult: TBenchResult);

  public
    class procedure Run; static;
  end;

implementation

uses
  System.StrUtils,
  WebSocket4D.Defaults;

const
  PassFormat       = '[PASS] %s';
  FailFormat       = '[FAIL] %s %s';
  BenchRowFormat   = '%-6s %-8s %9d x %8d B  %8.0f ms  %11.0f msg/s  %8.1f MB/s  ordered:%s';
  FailuresFormat   = 'Failures: %d';
  ClosedFormat     = '  closed: code=%d reason=%s clean=%s';
  CloseDetail      = 'code=%d reason=%s clean=%s';
  LengthDetail     = 'len=%d';
  BenchCommand     = 'bench %d %d %s';
  FragmentCommand  = 'frag:%s';
  PingCommand      = 'ping';
  CloseCommand     = 'close';
  PongHello        = 'pong-received:hello';
  PongMid          = 'pong-received:mid';
  ExpectedReason   = 'bye';
  DeflateMessage   = 'deflate message %d';
  BenchHeader      = 'Benchmarks (server -> client, loopback):';
  ModePoll         = 'poll';
  ModeThread       = 'thread';
  KindDeflate      = 'deflate';
  KindText         = 'text';
  KindBinary       = 'binary';
  KindTextFlag     = 't';
  KindBinaryFlag   = 'b';
  NormalClosure    = 1000;
  ServeSwitch      = 'serve';
  BenchOnlySwitch  = 'bench-only';
  ServingFormat    = 'Serving on port %d';

{ TBenchRunner }

class procedure TBenchRunner.Run;
begin
  const IsServe = FindCmdLineSwitch(ServeSwitch);
  if IsServe then
  begin
    Serve;
    Exit;
  end;

  const IsBenchOnly = FindCmdLineSwitch(BenchOnlySwitch);
  var Server: TBenchServer := nil;
  if not IsBenchOnly then
  begin
    Server := TBenchServer.Create(Port);
  end;

  const Runner = TBenchRunner.Create;
  try
    if not IsBenchOnly then
    begin
      Runner.RunFunctionalChecks;
    end;
    Runner.RunBenchmarks;
    const Summary = Format(FailuresFormat, [Runner.FFailures]);
    Writeln(Summary);
    const HasFailures = (Runner.FFailures > 0);
    if HasFailures then
    begin
      ExitCode := 1;
    end;
  finally
    Runner.Free;
    Server.Free;
  end;
end;

class procedure TBenchRunner.Serve;
begin
  const Server = TBenchServer.Create(Port);
  try
    const Forever = TEvent.Create(nil, True, False, '');
    try
      const ServingLine = Format(ServingFormat, [Port]);
      Writeln(ServingLine);
      Forever.WaitFor(INFINITE);
    finally
      Forever.Free;
    end;
  finally
    Server.Free;
  end;
end;

class function TBenchRunner.DecodeSeq(const Msg: TWsMessage; const IsText: Boolean): Integer;
begin
  if not IsText then
    Exit(PInteger(Msg.Payload)^);

  Result := 0;
  for var ByteIndex := 3 downto 0 do
  begin
    Result := (Result shl BitsPerSeqByte) or Msg.Payload[ByteIndex];
  end;
end;

procedure TBenchRunner.RunFunctionalChecks;
begin
  const Client = TWsDefaults.CreateClient;
  try
    Client.OnClose :=
      procedure(const Code: Word; const Reason: string; const Clean: Boolean)
      begin
        const CleanText = BoolToStr(Clean, True);
        const ClosedLine = Format(ClosedFormat, [Code, Reason, CleanText]);
        Writeln(ClosedLine);
      end;
    Client.Connect(BenchUrl);
    Expect('connect', Client.IsOpen);
    CheckEchoText(Client);
    CheckEchoBinary(Client);
    CheckFragmented(Client);
    CheckServerPing(Client);
    CheckClientPing(Client);
    Client.Close;
    Expect('client close', Client.State = TWsState.Closed);
  finally
    Client.Free;
  end;
  CheckServerClose;
  CheckDeflate;
end;

procedure TBenchRunner.CheckEchoText(const Client: TWebSocketClient);
begin
  Client.SendText(EchoSample);
  const Reply = NextText(Client);
  Expect('echo text', Reply = EchoSample, Reply);
end;

procedure TBenchRunner.CheckEchoBinary(const Client: TWebSocketClient);
begin
  var Data: TBytes;
  SetLength(Data, LargeEchoSize);
  for var Offset := 0 to High(Data) do
  begin
    Data[Offset] := Byte(Offset * 7);
  end;
  Client.SendBinary(Data);

  var Msg: TWsMessage;
  const IsReceived = Client.WaitPeek(Msg, WaitMs);
  const IsSame = (IsReceived and (Msg.Opcode = TWsOpcode.Binary) and (Msg.Len = Length(Data)) and
                  CompareMem(Msg.Payload, @Data[0], Length(Data)));
  if IsReceived then
  begin
    Client.Release;
  end;
  Expect('echo binary 70000 B', IsSame);
end;

procedure TBenchRunner.CheckFragmented(const Client: TWebSocketClient);
begin
  const Command = Format(FragmentCommand, [Alphabet]);
  Client.SendText(Command);
  const Reply = NextText(Client);
  Expect('fragmented + interleaved ping', Reply = Alphabet, Reply);
  const PongReply = NextText(Client);
  Expect('pong for interleaved ping', PongReply = PongMid, PongReply);
end;

procedure TBenchRunner.CheckServerPing(const Client: TWebSocketClient);
begin
  Client.SendText(PingCommand);
  const Reply = NextText(Client);
  Expect('auto pong', Reply = PongHello, Reply);
end;

procedure TBenchRunner.CheckClientPing(const Client: TWebSocketClient);
begin
  const PongEvent = TEvent.Create(nil, True, False, '');
  try
    var PongPayload := '';
    Client.OnPong :=
      procedure(const Payload: TBytes)
      begin
        PongPayload := TEncoding.UTF8.GetString(Payload);
        PongEvent.SetEvent;
      end;
    const PingBytes = TEncoding.UTF8.GetBytes(PingSample);
    Client.Ping(PingBytes);
    const WaitResult = PongEvent.WaitFor(WaitMs);
    const IsPonged = ((WaitResult = TWaitResult.wrSignaled) and (PongPayload = PingSample));
    Expect('client ping/pong', IsPonged, PongPayload);
    Client.OnPong := nil;
  finally
    PongEvent.Free;
  end;
end;

procedure TBenchRunner.CheckServerClose;
begin
  const Client = TWsDefaults.CreateClient;
  const Closed = TEvent.Create(nil, True, False, '');
  try
    var CloseCode: Word := 0;
    var CloseReason := '';
    var WasClean := False;
    Client.OnClose :=
      procedure(const Code: Word; const Reason: string; const Clean: Boolean)
      begin
        CloseCode   := Code;
        CloseReason := Reason;
        WasClean    := Clean;
        Closed.SetEvent;
      end;
    Client.Connect(BenchUrl);
    Client.SendText(CloseCommand);
    const WaitResult = Closed.WaitFor(WaitMs);
    const IsClosed = (WaitResult = TWaitResult.wrSignaled);
    const CleanText = BoolToStr(WasClean, True);
    const Detail = Format(CloseDetail, [CloseCode, CloseReason, CleanText]);
    const IsExpected = (IsClosed and (CloseCode = NormalClosure) and (CloseReason = ExpectedReason) and WasClean);
    Expect('server close', IsExpected, Detail);
  finally
    Client.Free;
    Closed.Free;
  end;
end;

procedure TBenchRunner.CheckDeflate;
begin
  const Client = TWsDefaults.CreateClient;
  try
    Client.UsePerMessageDeflate := True;
    Client.Connect(BenchUrl);
    Expect('permessage-deflate negotiated', Client.PerMessageDeflate.IsEnabled);
    CheckDeflateStream(Client);
    CheckDeflateEcho(Client);
    Client.Close;
  finally
    Client.Free;
  end;
end;

procedure TBenchRunner.CheckDeflateStream(const Client: TWebSocketClient);
begin
  const Command = Format(BenchCommand, [DeflateCount, DeflateSize, KindTextFlag]);
  Client.SendText(Command);
  var Received := 0;
  var Msg: TWsMessage;
  while (Received < DeflateCount) and Client.WaitPeek(Msg, WaitMs) do
  begin
    const IsExpected = ((Msg.Len = DeflateSize) and (DecodeSeq(Msg, True) = Received));
    const Name = Format(DeflateMessage, [Received]);
    const Detail = Format(LengthDetail, [Msg.Len]);
    Expect(Name, IsExpected, Detail);
    Client.Release;
    Inc(Received);
  end;
end;

procedure TBenchRunner.CheckDeflateEcho(const Client: TWebSocketClient);
begin
  const LongText = StringOfChar('z', LongTextSize);
  Client.SendText(LongText);
  const Reply = NextText(Client);
  const Detail = Format(LengthDetail, [Reply.Length]);
  Expect('deflate echo (compressed client frame)', Reply = LongText, Detail);
end;

function TBenchRunner.NextText(const Client: TWebSocketClient): string;
begin
  var Msg: TWsMessage;
  const IsReceived = Client.WaitPeek(Msg, WaitMs);
  if not IsReceived then
    Exit(TimeoutText);

  Result := Msg.AsString;
  Client.Release;
end;

procedure TBenchRunner.Expect(const Name: string; const Condition: Boolean; const Detail: string);
begin
  if Condition then
  begin
    const PassLine = Format(PassFormat, [Name]);
    Writeln(PassLine);
  end
  else
  begin
    const FailLine = Format(FailFormat, [Name, Detail]);
    Writeln(FailLine);
    Inc(FFailures);
  end;
end;

procedure TBenchRunner.RunBenchmarks;
begin
  Writeln;
  Writeln(BenchHeader);
  for var BenchCase in TBenchCase.StandardCases do
  begin
    RunCase(BenchCase);
  end;
end;

procedure TBenchRunner.RunCase(const BenchCase: TBenchCase);
begin
  const Client = TWsDefaults.CreateClient;
  try
    Client.DispatchMode         := BenchCase.Mode;
    Client.UsePerMessageDeflate := BenchCase.UseDeflate;
    const IsLargeMessage = (BenchCase.Size >= LargeMessageSize);
    if IsLargeMessage then
    begin
      Client.QueueCapacity := LargeMessageQueue;
    end;

    const BenchResult = MeasureCase(Client, BenchCase);
    ReportCase(BenchCase, BenchResult);
    Client.Close;
  finally
    Client.Free;
  end;
end;

function TBenchRunner.MeasureCase(const Client: TWebSocketClient; const BenchCase: TBenchCase): TBenchResult;
begin
  const Done = TEvent.Create(nil, True, False, '');
  try
    var Count := 0;
    var IsOrdered := True;
    const IsText = BenchCase.IsText;
    const Total = BenchCase.Count;
    const Handler: TWsMessageProc =
      procedure(const Msg: TWsMessage)
      begin
        const IsInOrder = (DecodeSeq(Msg, IsText) = Count);
        IsOrdered := IsOrdered and IsInOrder;
        Inc(Count);
        const IsLast = (Count = Total);
        if IsLast then
        begin
          Done.SetEvent;
        end;
      end;
    Client.OnMessage := Handler;
    Client.Connect(BenchUrl);

    const Kind = IfThen(IsText, KindTextFlag, KindBinaryFlag);
    const Command = Format(BenchCommand, [BenchCase.Count, BenchCase.Size, Kind]);
    const Watch = TStopwatch.StartNew;
    Client.SendText(Command);
    const IsPollMode = (BenchCase.Mode = TWsDispatchMode.Poll);
    if IsPollMode then
    begin
      var Msg: TWsMessage;
      while (Count < Total) and Client.WaitPeek(Msg, WaitMs) do
      begin
        Client.Drain(Handler);
      end;
    end
    else
    begin
      Done.WaitFor(BenchWaitMs);
    end;
    Watch.Stop;

    Result.Received  := Count;
    Result.IsOrdered := IsOrdered;
    Result.ElapsedMs := Watch.Elapsed.TotalMilliseconds;
  finally
    Done.Free;
  end;
end;

procedure TBenchRunner.ReportCase(const BenchCase: TBenchCase; const BenchResult: TBenchResult);
begin
  const Received = BenchResult.Received;
  const ElapsedMs = BenchResult.ElapsedMs;
  const IsComplete = (BenchResult.IsOrdered and (Received = BenchCase.Count));
  const Seconds = ElapsedMs / 1000;
  const MegaBytes = (Int64(Received) * BenchCase.Size) / BytesPerMb;
  const IsPollMode = (BenchCase.Mode = TWsDispatchMode.Poll);
  const ModeName = IfThen(IsPollMode, ModePoll, ModeThread);
  const PlainKind = IfThen(BenchCase.IsText, KindText, KindBinary);
  const KindName = IfThen(BenchCase.UseDeflate, KindDeflate, PlainKind);
  const CompleteText = BoolToStr(IsComplete, True);
  const Row = Format(BenchRowFormat, [ModeName, KindName, Received, BenchCase.Size, ElapsedMs, Received / Seconds,
                                      MegaBytes / Seconds, CompleteText]);
  Writeln(Row);
  if not IsComplete then
  begin
    Inc(FFailures);
  end;
end;

end.
