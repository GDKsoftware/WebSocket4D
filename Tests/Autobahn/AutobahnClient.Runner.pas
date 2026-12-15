unit AutobahnClient.Runner;

interface

uses
  WebSocket4D.Types,
  WebSocket4D.SpscQueue,
  WebSocket4D.Client;

type
  /// Drives the Autobahn|Testsuite fuzzing server: asks for the number of cases, runs each case by
  /// echoing every message back until the server closes, then asks the server to write its report.
  TAutobahnRunner = class
  private const
    DefaultServerUrl = 'ws://127.0.0.1:9001';
    Agent            = 'WebSocket4D';
    PollMs           = 100;
    ProgressEvery    = 25;

  private
    class function ServerUrl: string; static;
    class function CreateClient: TWebSocketClient; static;
    class function ReadCaseCount: Integer; static;
    class procedure RunCase(const CaseNumber: Integer; const CaseCount: Integer); static;
    class procedure EchoUntilClosed(const Client: TWebSocketClient); static;
    class procedure Echo(const Client: TWebSocketClient; const Msg: TWsMessage); static;
    class procedure UpdateReports; static;
    class procedure WaitUntilClosed(const Client: TWebSocketClient); static;

  public
    class procedure Run; static;
  end;

implementation

uses
  System.SysUtils,
  WebSocket4D.Defaults,
  WebSocket4D.Exceptions;

const
  CaseCountFormat     = '%s/getCaseCount';
  RunCaseFormat       = '%s/runCase?case=%d&agent=%s';
  UpdateReportsFormat = '%s/updateReports?agent=%s';
  CaseCountLine       = 'Running %d cases against %s';
  ProgressLine        = 'case %d/%d';
  CaseErrorLine       = 'case %d: %s: %s';
  DoneLine            = 'Done; the report is in the fuzzing server''s reports/clients folder';
  NoCaseCountMessage  = 'The fuzzing server did not send a case count';
  ServerSwitch        = 'url';

{ TAutobahnRunner }

class procedure TAutobahnRunner.Run;
begin
  const CaseCount = ReadCaseCount;
  const Url = ServerUrl;
  const StartLine = Format(CaseCountLine, [CaseCount, Url]);
  Writeln(StartLine);

  for var CaseNumber := 1 to CaseCount do
  begin
    RunCase(CaseNumber, CaseCount);
  end;

  UpdateReports;
  Writeln(DoneLine);
end;

class function TAutobahnRunner.ServerUrl: string;
begin
  var Value: string;
  const HasValue = FindCmdLineSwitch(ServerSwitch, Value);
  if HasValue then
  begin
    Result := Value;
  end
  else
  begin
    Result := DefaultServerUrl;
  end;
end;

class function TAutobahnRunner.CreateClient: TWebSocketClient;
begin
  Result := TWsDefaults.CreateClient;
  Result.UsePerMessageDeflate := True;
end;

class function TAutobahnRunner.ReadCaseCount: Integer;
begin
  Result := 0;
  const Client = CreateClient;
  try
    const Url = Format(CaseCountFormat, [ServerUrl]);
    Client.Connect(Url);
    while Client.State <> TWsState.Closed do
    begin
      var Msg: TWsMessage;
      if Client.WaitPeek(Msg, PollMs) then
      begin
        const Text = Msg.AsString;
        Result := StrToIntDef(Text, 0);
        Client.Release;
      end;
    end;
  finally
    Client.Free;
  end;

  const HasCases = (Result > 0);
  if not HasCases then
    raise EWebSocketError.Create(NoCaseCountMessage);
end;

class procedure TAutobahnRunner.RunCase(const CaseNumber: Integer; const CaseCount: Integer);
begin
  const IsProgressCase = ((CaseNumber mod ProgressEvery) = 0);
  if IsProgressCase then
  begin
    const Progress = Format(ProgressLine, [CaseNumber, CaseCount]);
    Writeln(Progress);
  end;

  const Client = CreateClient;
  try
    try
      const Url = Format(RunCaseFormat, [ServerUrl, CaseNumber, Agent]);
      Client.Connect(Url);
      EchoUntilClosed(Client);
    except
      on E: EWebSocketError do
      begin
        const ErrorLine = Format(CaseErrorLine, [CaseNumber, E.ClassName, E.Message]);
        Writeln(ErrorLine);
      end;
    end;
  finally
    Client.Free;
  end;
end;

class procedure TAutobahnRunner.EchoUntilClosed(const Client: TWebSocketClient);
begin
  while Client.State <> TWsState.Closed do
  begin
    var Msg: TWsMessage;
    if Client.WaitPeek(Msg, PollMs) then
    begin
      try
        Echo(Client, Msg);
      finally
        Client.Release;
      end;
    end;
  end;
end;

class procedure TAutobahnRunner.Echo(const Client: TWebSocketClient; const Msg: TWsMessage);
begin
  if not Client.IsOpen then
    Exit;

  if Msg.IsText then
  begin
    Client.SendTextUtf8(Msg.Payload, Msg.Len);
  end
  else
  begin
    Client.SendBinary(Msg.Payload, Msg.Len);
  end;
end;

class procedure TAutobahnRunner.UpdateReports;
begin
  const Client = CreateClient;
  try
    const Url = Format(UpdateReportsFormat, [ServerUrl, Agent]);
    Client.Connect(Url);
    WaitUntilClosed(Client);
  finally
    Client.Free;
  end;
end;

class procedure TAutobahnRunner.WaitUntilClosed(const Client: TWebSocketClient);
begin
  while Client.State <> TWsState.Closed do
  begin
    var Msg: TWsMessage;
    if Client.WaitPeek(Msg, PollMs) then
    begin
      Client.Release;
    end;
  end;
end;

end.
