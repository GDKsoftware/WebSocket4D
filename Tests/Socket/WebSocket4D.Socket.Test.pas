unit WebSocket4D.Socket.Test;

interface

uses
  DUnitX.TestFramework,
  IdContext,
  IdTCPClient,
  IdTCPServer,
  WebSocket4D.Socket;

type
  /// Runs against the socket of the platform under test (Winsock or Linux), over a
  /// loopback connection to an Indy server.
  [TestFixture]
  TWsPlatformSocketTests = class
  private
    FServer: TIdTCPServer;
    FClient: TIdTCPClient;
    FSocket: IWsSocket;
    FGreeting: string;
    FClosesAtOnce: Boolean;

    procedure ServeConnection(AContext: TIdContext);
    procedure ConnectSocket;

  public
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Wait_NoData_TimesOut;

    [Test]
    procedure Receive_PeerSentData_ReturnsIt;

    [Test]
    procedure Receive_PeerClosed_ReturnsEndOfStream;

    [Test]
    procedure Send_PeerClosed_FailsWithoutEndingProcess;

    [Test]
    procedure Shutdown_FromOtherThread_WakesReceive;

    [Test]
    procedure Setup_TuningCalls_Succeed;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  IdGlobal,
  WebSocket4D.Defaults;

const
  LocalHost       = '127.0.0.1';
  AnyPort         = 0;
  TimeoutMs       = 5000;
  ShortWaitMs     = 50;
  IdleWaitMs      = 10;
  SendAttempts    = 200;
  ReceiveBufferKb = 64 * 1024;
  Greeting        = 'hello';
  ChunkSize       = 4096;
  NotSentMessage  = 'A send to a closed connection must fail within %d attempts';
  NotWokenMessage = 'Shutdown must wake a Receive blocked on another thread';

{ TWsPlatformSocketTests }

procedure TWsPlatformSocketTests.ServeConnection(AContext: TIdContext);
begin
  const Connection = AContext.Connection;
  if not FGreeting.IsEmpty then
  begin
    Connection.IOHandler.Write(FGreeting, IndyTextEncoding_UTF8);
    FGreeting := '';
  end;
  if FClosesAtOnce then
  begin
    Connection.Disconnect;
    Exit;
  end;
  Connection.IOHandler.CheckForDataOnSource(IdleWaitMs);
end;

procedure TWsPlatformSocketTests.ConnectSocket;
begin
  FServer := TIdTCPServer.Create(nil);
  const Binding = FServer.Bindings.Add;
  Binding.IP        := LocalHost;
  Binding.Port      := AnyPort;
  FServer.OnExecute := ServeConnection;
  FServer.Active    := True;

  FClient := TIdTCPClient.Create(nil);
  FClient.Host           := LocalHost;
  FClient.Port           := Binding.Port;
  FClient.ConnectTimeout := TimeoutMs;
  FClient.Connect;

  const Handle = TWsSocketHandle(FClient.Socket.Binding.Handle);
  const Factory = TWsDefaults.Platform;
  FSocket := Factory.Wrap(Handle);
end;

procedure TWsPlatformSocketTests.TearDown;
begin
  FSocket := nil;
  if Assigned(FClient) then
  begin
    FClient.Disconnect;
  end;
  FreeAndNil(FClient);
  if Assigned(FServer) then
  begin
    FServer.Active := False;
  end;
  FreeAndNil(FServer);
end;

procedure TWsPlatformSocketTests.Wait_NoData_TimesOut;
begin
  ConnectSocket;

  const Ready = FSocket.Wait(TWsSocketDirection.Read, ShortWaitMs);

  Assert.AreEqual(TWsSocketResult.TimedOut, Ready);
end;

procedure TWsPlatformSocketTests.Receive_PeerSentData_ReturnsIt;
begin
  FGreeting := Greeting;
  ConnectSocket;

  const Ready = FSocket.Wait(TWsSocketDirection.Read, TimeoutMs);
  var Buffer: TBytes;
  SetLength(Buffer, ChunkSize);
  const Count = FSocket.Receive(@Buffer[0], Length(Buffer));

  Assert.AreEqual(TWsSocketResult.Ready, Ready);
  Assert.AreEqual(Greeting, TEncoding.UTF8.GetString(Buffer, 0, Count));
end;

procedure TWsPlatformSocketTests.Receive_PeerClosed_ReturnsEndOfStream;
begin
  FClosesAtOnce := True;
  ConnectSocket;

  FSocket.Wait(TWsSocketDirection.Read, TimeoutMs);
  var Buffer: TBytes;
  SetLength(Buffer, ChunkSize);
  const Count = FSocket.Receive(@Buffer[0], Length(Buffer));

  Assert.AreEqual(0, Count);
end;

procedure TWsPlatformSocketTests.Send_PeerClosed_FailsWithoutEndingProcess;
begin
  FClosesAtOnce := True;
  ConnectSocket;
  FSocket.Wait(TWsSocketDirection.Read, TimeoutMs);

  // The first sends may still succeed; once the peer answers with a reset, a send
  // fails. On POSIX without MSG_NOSIGNAL that send would end the test process.
  var Buffer: TBytes;
  SetLength(Buffer, ChunkSize);
  var Attempt := 0;
  var HasFailed := False;
  while not HasFailed and (Attempt < SendAttempts) do
  begin
    Inc(Attempt);
    HasFailed := (FSocket.Send(@Buffer[0], Length(Buffer)) = TWsSocketResult.Failed);
    if not HasFailed then
    begin
      TThread.Sleep(IdleWaitMs);
    end;
  end;

  Assert.IsTrue(HasFailed, Format(NotSentMessage, [SendAttempts]));
end;

procedure TWsPlatformSocketTests.Shutdown_FromOtherThread_WakesReceive;
begin
  ConnectSocket;
  const Socket = FSocket;
  const Woken = TEvent.Create(nil, True, False, '');
  const Reader = TThread.CreateAnonymousThread(
    procedure
    begin
      var Buffer: TBytes;
      SetLength(Buffer, ChunkSize);
      Socket.Receive(@Buffer[0], Length(Buffer));
      Woken.SetEvent;
    end);
  Reader.Start;
  TThread.Sleep(ShortWaitMs);

  Socket.Shutdown;

  const WaitResult = Woken.WaitFor(TimeoutMs);
  // A reader that never woke still holds the event, so it is freed only on success.
  if WaitResult = TWaitResult.wrSignaled then
  begin
    Woken.Free;
  end;
  Assert.AreEqual<TWaitResult>(TWaitResult.wrSignaled, WaitResult, NotWokenMessage);
end;

procedure TWsPlatformSocketTests.Setup_TuningCalls_Succeed;
begin
  ConnectSocket;

  const NoDelayResult = FSocket.SetNoDelay;
  const BufferResult = FSocket.SetReceiveBufferSize(ReceiveBufferKb);
  const NonBlockingResult = FSocket.SetNonBlocking;
  FSocket.PrepareThread;

  Assert.AreNotEqual(TWsSocketResult.Failed, NoDelayResult);
  Assert.AreNotEqual(TWsSocketResult.Failed, BufferResult);
  Assert.AreNotEqual(TWsSocketResult.Failed, NonBlockingResult);
end;

end.
