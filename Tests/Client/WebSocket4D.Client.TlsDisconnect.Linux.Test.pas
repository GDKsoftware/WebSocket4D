unit WebSocket4D.Client.TlsDisconnect.Linux.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Types,
  WebSocket4D.Client,
  WebSocket4D.Client.TestServer,
  WebSocket4D.Socket.Linux.SigPipeCounter,
  WebSocket4D.Tls.TaurusTLS.TestCertificate;

type
  /// Releases wss:// connections on another thread than the one that connected. Closing the client
  /// frees the TLS session, and OpenSSL's SSL_shutdown then writes to a socket that is already shut
  /// down, which raises SIGPIPE on a thread that does not block it. SIGPIPE exists on Linux only,
  /// so the test project lists this unit for Linux targets only.
  [TestFixture]
  TWsClientTlsDisconnectTests = class
  private const
    /// Whether SSL_shutdown still writes depends on what the reader thread saw first.
    RaceIterations   = 50;
    /// After a clean close by the server it always writes.
    ClosedIterations = 5;

  private
    FCounter: TWsSigPipeCounter;
    FCertificate: TWsTaurusTestCertificate;
    FServer: TWsTestServer;
    FClient: TWebSocketClient;

    class procedure RunOnNewThread(const Work: TProc); static;
    function NewClient: TWebSocketClient;
    procedure CloseFromReader(const Msg: TWsMessage);
    procedure ConnectAndWaitForClose;

  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Disconnect_OpenConnectionOnOtherThread_RaisesNoSigPipe;

    [Test]
    procedure Disconnect_ClosedByServerOnOtherThread_RaisesNoSigPipe;

    [Test]
    procedure Free_ClosedByServerOnOtherThread_RaisesNoSigPipe;
  end;

implementation

uses
  System.Classes,
  System.Diagnostics,
  WebSocket4D.Defaults;

const
  EchoText         = 'echo';
  WaitMs           = 5000;
  PollMs           = 1;
  NoSignals        = 0;
  NotClosedMessage = 'The connection did not close in time';

{ TWsClientTlsDisconnectTests }

procedure TWsClientTlsDisconnectTests.Setup;
begin
  FCounter     := TWsSigPipeCounter.Create;
  FCertificate := TWsTaurusTestCertificate.Create;
  const TlsHandler = FCertificate.CreateServerHandler;
  FServer := TWsTestServer.CreateSecure(TlsHandler);
end;

procedure TWsClientTlsDisconnectTests.TearDown;
begin
  FreeAndNil(FClient);
  FreeAndNil(FServer);
  FreeAndNil(FCertificate);
  FreeAndNil(FCounter);
end;

class procedure TWsClientTlsDisconnectTests.RunOnNewThread(const Work: TProc);
begin
  var ErrorText := '';
  const Worker = TThread.CreateAnonymousThread(
    procedure
    begin
      TWsSigPipeCounter.UnblockForThread;
      try
        Work();
      except
        on E: Exception do
          ErrorText := E.ToString;
      end;
    end);
  try
    Worker.FreeOnTerminate := False;
    Worker.Start;
    Worker.WaitFor;
  finally
    Worker.Free;
  end;
  Assert.AreEqual('', ErrorText);
end;

function TWsClientTlsDisconnectTests.NewClient: TWebSocketClient;
begin
  Result := TWsDefaults.CreateClient;
  var Options := Result.TlsOptions;
  Options.VerifyPeer := False;
  Result.TlsOptions  := Options;
end;

procedure TWsClientTlsDisconnectTests.CloseFromReader(const Msg: TWsMessage);
begin
  // On the reader thread, Close only sends the Close frame: the connection stays unreleased.
  FClient.Close;
end;

procedure TWsClientTlsDisconnectTests.ConnectAndWaitForClose;
begin
  FClient.OnReaderMessage := CloseFromReader;
  FClient.Connect(FServer.Url);
  FClient.SendText(EchoText);

  const Elapsed = TStopwatch.StartNew;
  while (FClient.State <> TWsState.Closed) and (Elapsed.ElapsedMilliseconds < WaitMs) do
  begin
    TThread.Sleep(PollMs);
  end;
  Assert.AreEqual<TWsState>(TWsState.Closed, FClient.State, NotClosedMessage);
end;

procedure TWsClientTlsDisconnectTests.Disconnect_OpenConnectionOnOtherThread_RaisesNoSigPipe;
begin
  for var Iteration := 1 to RaceIterations do
  begin
    FClient := NewClient;
    RunOnNewThread(
      procedure
      begin
        FClient.Connect(FServer.Url);
      end);

    RunOnNewThread(
      procedure
      begin
        FClient.Disconnect;
      end);
    FreeAndNil(FClient);
  end;

  Assert.AreEqual(NoSignals, FCounter.Count);
end;

procedure TWsClientTlsDisconnectTests.Disconnect_ClosedByServerOnOtherThread_RaisesNoSigPipe;
begin
  for var Iteration := 1 to ClosedIterations do
  begin
    FClient := NewClient;
    RunOnNewThread(ConnectAndWaitForClose);

    RunOnNewThread(
      procedure
      begin
        FClient.Disconnect;
      end);
    FreeAndNil(FClient);
  end;

  Assert.AreEqual(NoSignals, FCounter.Count);
end;

procedure TWsClientTlsDisconnectTests.Free_ClosedByServerOnOtherThread_RaisesNoSigPipe;
begin
  for var Iteration := 1 to ClosedIterations do
  begin
    FClient := NewClient;
    RunOnNewThread(ConnectAndWaitForClose);

    RunOnNewThread(
      procedure
      begin
        FreeAndNil(FClient);
      end);
  end;

  Assert.AreEqual(NoSignals, FCounter.Count);
end;

end.
