unit WebSocket4D.Client.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Types,
  WebSocket4D.Client;

type
  [TestFixture]
  TWsClientTests = class
  private
    class function EchoOnce(const Client: TWebSocketClient): Boolean; static;
    class function IgnoreMessage: TWsMessageProc; static;
    class procedure AssertTrickleTimesOut(const Payload: TBytes; const Scheme: string); static;
    class procedure SkipPeerVerification(const Client: TWebSocketClient); static;

  public
    [Test]
    procedure Create_NilFactory_RaisesGuard;

    [Test]
    procedure Create_Default_IsClosed;

    [Test]
    procedure Connect_PortRefused_RaisesTransportErrorAndStaysClosed;

    [Test]
    procedure Connect_MaxMessageSizeZero_RaisesGuard;

    [Test]
    procedure Connect_HandshakeTimeoutZero_RaisesGuard;

    [Test]
    [TestCase('BelowZstdMinimum', '9')]
    [TestCase('AboveZstdMaximum', '32')]
    procedure Connect_MaxZstdWindowLogOutOfRange_RaisesGuard(const WindowLog: Integer);

    [Test]
    procedure Connect_HandshakeWithinDeadline_Opens;

    [Test]
    procedure Connect_UpgradeResponseTrickles_RaisesHandshakeTimeout;

    [Test]
    procedure Connect_TlsHandshakeTrickles_RaisesHandshakeTimeout;

    [Test]
    procedure Connect_DeadlinePassesBeforeTcpConnect_RaisesWithoutConnecting;

    [Test]
    procedure Connect_TlsServer_OpensAndEchoes;

    [Test]
    procedure Connect_WatchdogFiresAfterUpgradeRead_RaisesHandshakeTimeout;

    [Test]
    [TestCase('NoStatus', '1005')]
    [TestCase('Abnormal', '1006')]
    [TestCase('TlsHandshake', '1015')]
    [TestCase('BelowRange', '999')]
    [TestCase('AboveRange', '5000')]
    procedure Close_CodeNotAllowedOnWire_Raises(const Code: Integer);

    [Test]
    procedure Ping_PayloadOver125Bytes_Raises;

    [Test]
    procedure Connect_CompressionConflictsWithUrl_RaisesBeforeNetwork;

    [Test]
    procedure Connect_HeaderWithLineBreak_RaisesBeforeNetwork;

    [Test]
    procedure Connect_ProtocolsWithLineBreak_RaisesBeforeNetwork;

    [Test]
    procedure Connect_WithProtocols_ReturnsSelectedProtocol;

    [Test]
    procedure Connect_ThreadModeWithoutOnMessage_RaisesBeforeNetwork;

    [Test]
    procedure Connect_ThreadModeWithOnMessage_DeliversMessage;

    [Test]
    procedure OnReaderMessage_AssignedBeforeConnect_RunsForMessage;

    [Test]
    procedure OnReaderMessage_AssignedWhileConnected_Raises;

    [Test]
    procedure OnMessage_AssignedWhileConnected_Raises;

    [Test]
    procedure OnReaderMessage_AssignedAfterDisconnect_IsAccepted;
  end;

implementation

uses
  System.SyncObjs,
  System.Diagnostics,
  WebSocket4D.Exceptions,
  WebSocket4D.SpscQueue,
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Factory,
  WebSocket4D.Tls.DelayedFactory,
  WebSocket4D.Tls.Indy.Factory,
  WebSocket4D.Tls.Indy.TestCertificate,
  WebSocket4D.Client.TestServer,
  WebSocket4D.Client.TrickleServer;

const
  GuardMessage   = 'Create must refuse a nil TLS factory';
  RefusedUrl     = 'ws://127.0.0.1:1';
  RefusedMessage = 'A refused connection must surface as EWebSocketTransportError';
  SizeMessage    = 'Connect must refuse a size of zero before touching the network';
  OversizedPing  = 126;
  PingTooLong    = 'Ping payload exceeds 125 bytes';
  ZstdStreamUrl  = 'ws://127.0.0.1:1/?v=10&compress=zstd-stream';
  ConflictText   = 'TransportCompression disagrees with the compress parameter in the URL';
  NoHandlerText  = 'DispatchMode Thread needs an OnMessage handler; without one, received messages would be discarded';
  HandlerLocked  = 'OnMessage and OnReaderMessage cannot be assigned while connected; call Disconnect first';
  BrokenHeader   = 'X-Raw: a'#13#10'Injected: b';
  BrokenProtocol = 'chat'#13#10'Injected: b';
  OfferedList    = 'superchat, chat';
  FirstOffered   = 'superchat';
  EchoText       = 'echo';
  WaitMs         = 5000;
  TimeoutGuard   = 'Connect must refuse a HandshakeTimeout of zero before touching the network';
  WindowGuard    = 'Connect must refuse a MaxZstdWindowLog zstd cannot use before touching the network';
  DeadlineMs     = 500;
  SlackMs        = 1500;
  TrickleMs      = 50;
  PlainScheme    = 'ws';
  SecureScheme   = 'wss';
  TimeoutText    = 'Handshake did not complete within %d ms';
  LateMessage    = 'Connect took %d ms; the handshake deadline of %d ms must stop it';
  RefusedTlsUrl  = 'wss://127.0.0.1:1';
  ShortDeadline  = 50;
  SlowCreateMs   = 200;
  NoDelayMs      = 0;
  TlsDeadlineMs  = 1000;
  StalledReadMs  = 1500;
  AttachedText   = 'No connection may be attempted once the handshake deadline has passed';
  NoReadText     = 'The upgrade response must have been read before the deadline for this test to mean anything';

{ TWsClientTests }

class function TWsClientTests.EchoOnce(const Client: TWebSocketClient): Boolean;
begin
  Client.SendText(EchoText);
  var Msg: TWsMessage;
  Result := Client.WaitPeek(Msg, WaitMs);
  if Result then
  begin
    Client.Release;
  end;
end;

class function TWsClientTests.IgnoreMessage: TWsMessageProc;
begin
  Result :=
    procedure(const Msg: TWsMessage)
    begin
    end;
end;

class procedure TWsClientTests.AssertTrickleTimesOut(const Payload: TBytes; const Scheme: string);
begin
  const Server = TWsTrickleServer.Create(Payload, TrickleMs);
  const Client = TWebSocketClient.Create;
  try
    Client.HandshakeTimeout := DeadlineMs;
    const Url = Server.Url(Scheme);
    const ExpectedMessage = Format(TimeoutText, [DeadlineMs]);
    const Stopwatch = TStopwatch.StartNew;

    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.Connect(Url);
      end,
      EWebSocketHandshakeError,
      ExpectedMessage);

    const ElapsedMs = Stopwatch.ElapsedMilliseconds;
    const IsInTime = (ElapsedMs < DeadlineMs + SlackMs);
    const LateText = Format(LateMessage, [ElapsedMs, DeadlineMs]);
    Assert.IsTrue(IsInTime, LateText);
    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
    Server.Free;
  end;
end;

class procedure TWsClientTests.SkipPeerVerification(const Client: TWebSocketClient);
begin
  var Options := Client.TlsOptions;
  Options.VerifyPeer := False;
  Client.TlsOptions  := Options;
end;

procedure TWsClientTests.Create_NilFactory_RaisesGuard;
begin
  Assert.WillRaise(
    procedure
    begin
      const NoFactory: IWsTlsFactory = nil;
      TWebSocketClient.Create(NoFactory).Free;
    end,
    EWebSocketError,
    GuardMessage);
end;

procedure TWsClientTests.Create_Default_IsClosed;
begin
  const Client = TWebSocketClient.Create;
  try
    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_PortRefused_RaisesTransportErrorAndStaysClosed;
begin
  const Client = TWebSocketClient.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        Client.Connect(RefusedUrl);
      end,
      EWebSocketTransportError,
      RefusedMessage);

    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_MaxMessageSizeZero_RaisesGuard;
begin
  const Client = TWebSocketClient.Create;
  try
    Client.MaxMessageSize := 0;

    Assert.WillRaise(
      procedure
      begin
        Client.Connect(RefusedUrl);
      end,
      EWebSocketError,
      SizeMessage);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_HandshakeTimeoutZero_RaisesGuard;
begin
  const Client = TWebSocketClient.Create;
  try
    Client.HandshakeTimeout := 0;

    Assert.WillRaise(
      procedure
      begin
        Client.Connect(RefusedUrl);
      end,
      EWebSocketError,
      TimeoutGuard);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_MaxZstdWindowLogOutOfRange_RaisesGuard(const WindowLog: Integer);
begin
  const Client = TWebSocketClient.Create;
  try
    Client.MaxZstdWindowLog := WindowLog;

    Assert.WillRaise(
      procedure
      begin
        Client.Connect(RefusedUrl);
      end,
      EWebSocketError,
      WindowGuard);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_HandshakeWithinDeadline_Opens;
begin
  const Server = TWsTestServer.Create;
  const Client = TWebSocketClient.Create;
  try
    Client.HandshakeTimeout := WaitMs;

    Client.Connect(Server.Url);

    Assert.IsTrue(Client.IsOpen);
    Assert.IsTrue(EchoOnce(Client));
  finally
    Client.Free;
    Server.Free;
  end;
end;

procedure TWsClientTests.Connect_UpgradeResponseTrickles_RaisesHandshakeTimeout;
begin
  const Payload = TWsTrickleServer.UpgradeResponse;

  AssertTrickleTimesOut(Payload, PlainScheme);
end;

procedure TWsClientTests.Connect_TlsHandshakeTrickles_RaisesHandshakeTimeout;
begin
  const Payload = TWsTrickleServer.TlsRecord;

  AssertTrickleTimesOut(Payload, SecureScheme);
end;

procedure TWsClientTests.Connect_DeadlinePassesBeforeTcpConnect_RaisesWithoutConnecting;
begin
  const Inner: IWsTlsFactory = TWsIndyTlsFactory.Create;
  const Delayed = TWsDelayedTlsFactory.Create(Inner, SlowCreateMs, NoDelayMs);
  const Factory: IWsTlsFactory = Delayed;
  const Client = TWebSocketClient.Create(Factory);
  try
    Client.HandshakeTimeout := ShortDeadline;
    const ExpectedMessage = Format(TimeoutText, [ShortDeadline]);

    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.Connect(RefusedTlsUrl);
      end,
      EWebSocketHandshakeError,
      ExpectedMessage);

    Assert.IsFalse(Delayed.IsAttached, AttachedText);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_TlsServer_OpensAndEchoes;
begin
  const Certificate = TWsIndyTestCertificate.Create;
  const Server = TWsTestServer.CreateSecure(Certificate.CertFile, Certificate.KeyFile);
  const Client = TWebSocketClient.Create;
  try
    SkipPeerVerification(Client);

    Client.Connect(Server.Url);

    Assert.IsTrue(Client.IsOpen);
    Assert.IsTrue(EchoOnce(Client));
  finally
    Client.Free;
    Server.Free;
    Certificate.Free;
  end;
end;

procedure TWsClientTests.Connect_WatchdogFiresAfterUpgradeRead_RaisesHandshakeTimeout;
begin
  const Certificate = TWsIndyTestCertificate.Create;
  const Server = TWsTestServer.CreateSecure(Certificate.CertFile, Certificate.KeyFile);
  const Inner: IWsTlsFactory = TWsIndyTlsFactory.Create;
  const Delayed = TWsDelayedTlsFactory.Create(Inner, NoDelayMs, StalledReadMs);
  const Factory: IWsTlsFactory = Delayed;
  const Client = TWebSocketClient.Create(Factory);
  try
    SkipPeerVerification(Client);
    Client.HandshakeTimeout := TlsDeadlineMs;
    const ExpectedMessage = Format(TimeoutText, [TlsDeadlineMs]);

    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.Connect(Server.Url);
      end,
      EWebSocketHandshakeError,
      ExpectedMessage);

    Assert.IsTrue(Delayed.HasDelayedRead, NoReadText);
    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
    Server.Free;
    Certificate.Free;
  end;
end;

procedure TWsClientTests.Close_CodeNotAllowedOnWire_Raises(const Code: Integer);
begin
  const Client = TWebSocketClient.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        Client.Close(Code);
      end,
      EWebSocketError);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Ping_PayloadOver125Bytes_Raises;
begin
  var Payload: TBytes;
  SetLength(Payload, OversizedPing);
  const Client = TWebSocketClient.Create;
  try
    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.Ping(Payload);
      end,
      EWebSocketError,
      PingTooLong);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_CompressionConflictsWithUrl_RaisesBeforeNetwork;
begin
  const Client = TWebSocketClient.Create;
  try
    Client.TransportCompression := TWsTransportCompression.ZlibStream;

    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.Connect(ZstdStreamUrl);
      end,
      EWebSocketError,
      ConflictText);

    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_HeaderWithLineBreak_RaisesBeforeNetwork;
begin
  const Client = TWebSocketClient.Create;
  try
    Client.Headers.Add(BrokenHeader);

    Assert.WillRaise(
      procedure
      begin
        Client.Connect(RefusedUrl);
      end,
      EWebSocketError);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_ProtocolsWithLineBreak_RaisesBeforeNetwork;
begin
  const Client = TWebSocketClient.Create;
  try
    Client.Protocols := BrokenProtocol;

    Assert.WillRaise(
      procedure
      begin
        Client.Connect(RefusedUrl);
      end,
      EWebSocketError);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_WithProtocols_ReturnsSelectedProtocol;
begin
  const Server = TWsTestServer.Create;
  const Client = TWebSocketClient.Create;
  try
    Client.Protocols := OfferedList;

    Client.Connect(Server.Url);

    Assert.AreEqual(FirstOffered, Client.Protocol);
    Assert.IsTrue(EchoOnce(Client));
  finally
    Client.Free;
    Server.Free;
  end;
end;

procedure TWsClientTests.Connect_ThreadModeWithoutOnMessage_RaisesBeforeNetwork;
begin
  const Client = TWebSocketClient.Create;
  try
    Client.DispatchMode := TWsDispatchMode.Thread;

    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.Connect(RefusedUrl);
      end,
      EWebSocketError,
      NoHandlerText);
  finally
    Client.Free;
  end;
end;

procedure TWsClientTests.Connect_ThreadModeWithOnMessage_DeliversMessage;
begin
  const Server = TWsTestServer.Create;
  const Received = TEvent.Create(nil, True, False, '');
  const Client = TWebSocketClient.Create;
  try
    var ReceivedText := '';
    Client.DispatchMode := TWsDispatchMode.Thread;
    Client.OnMessage :=
      procedure(const Msg: TWsMessage)
      begin
        ReceivedText := Msg.AsString;
        Received.SetEvent;
      end;
    Client.Connect(Server.Url);

    Client.SendText(EchoText);
    const WaitResult = Received.WaitFor(WaitMs);

    Assert.AreEqual<TWaitResult>(TWaitResult.wrSignaled, WaitResult);
    Assert.AreEqual(EchoText, ReceivedText);
  finally
    Client.Free;
    Received.Free;
    Server.Free;
  end;
end;

procedure TWsClientTests.OnReaderMessage_AssignedBeforeConnect_RunsForMessage;
begin
  const Server = TWsTestServer.Create;
  const Client = TWebSocketClient.Create;
  try
    var Calls := 0;
    Client.OnReaderMessage :=
      procedure(const Msg: TWsMessage)
      begin
        AtomicIncrement(Calls);
      end;
    Client.Connect(Server.Url);

    const IsEchoed = EchoOnce(Client);

    Assert.IsTrue(IsEchoed);
    Assert.AreEqual(1, Calls);
  finally
    Client.Free;
    Server.Free;
  end;
end;

procedure TWsClientTests.OnReaderMessage_AssignedWhileConnected_Raises;
begin
  const Server = TWsTestServer.Create;
  const Client = TWebSocketClient.Create;
  try
    Client.Connect(Server.Url);

    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.OnReaderMessage := IgnoreMessage();
      end,
      EWebSocketError,
      HandlerLocked);
  finally
    Client.Free;
    Server.Free;
  end;
end;

procedure TWsClientTests.OnMessage_AssignedWhileConnected_Raises;
begin
  const Server = TWsTestServer.Create;
  const Client = TWebSocketClient.Create;
  try
    Client.DispatchMode := TWsDispatchMode.Thread;
    Client.OnMessage := IgnoreMessage();
    Client.Connect(Server.Url);

    Assert.WillRaiseWithMessage(
      procedure
      begin
        Client.OnMessage := nil;
      end,
      EWebSocketError,
      HandlerLocked);
  finally
    Client.Free;
    Server.Free;
  end;
end;

procedure TWsClientTests.OnReaderMessage_AssignedAfterDisconnect_IsAccepted;
begin
  const Server = TWsTestServer.Create;
  const Client = TWebSocketClient.Create;
  try
    Client.Connect(Server.Url);
    Client.Disconnect;

    Assert.WillNotRaise(
      procedure
      begin
        Client.OnReaderMessage := IgnoreMessage();
      end);
  finally
    Client.Free;
    Server.Free;
  end;
end;

end.
