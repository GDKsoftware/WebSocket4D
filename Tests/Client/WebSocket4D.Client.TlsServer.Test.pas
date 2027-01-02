unit WebSocket4D.Client.TlsServer.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Types,
  WebSocket4D.Client,
  WebSocket4D.Tls.TaurusTLS.TestCertificate;

type
  /// Client tests against a wss:// test server with a self-signed certificate. The tests that
  /// are not about verification turn VerifyPeer off.
  [TestFixture]
  TWsClientTlsServerTests = class
  private
    FCertificate: TWsTaurusTestCertificate;

    class function EchoOnce(const Client: TWebSocketClient): Boolean; static;
    class procedure SkipPeerVerification(const Client: TWebSocketClient); static;

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Connect_TlsServer_OpensAndEchoes;

    [Test]
    procedure Connect_SelfSignedCertificateWithVerifyPeer_RaisesTransportError;

    [Test]
    procedure Connect_WatchdogFiresAfterUpgradeRead_RaisesHandshakeTimeout;

    [Test]
    procedure SendBinary_ServerStopsReading_RaisesAfterSendTimeout;

    [Test]
    procedure Destroy_ServerStopsReading_ReturnsWithinCloseTimeout;
  end;

implementation

uses
  WebSocket4D.Exceptions,
  WebSocket4D.SpscQueue,
  WebSocket4D.Tls.Factory,
  WebSocket4D.Tls.DelayedFactory,
  WebSocket4D.Defaults,
  WebSocket4D.Client.TestServer,
  WebSocket4D.Client.StalledServer,
  WebSocket4D.Client.StallScenario;

const
  EchoText      = 'echo';
  WaitMs        = 5000;
  TimeoutText   = 'Handshake did not complete within %d ms';
  NoDelayMs     = 0;
  TlsDeadlineMs = 1000;
  StalledReadMs = 1500;
  NoReadText    = 'The upgrade response must have been read before the deadline for this test to mean anything';

{ TWsClientTlsServerTests }

class function TWsClientTlsServerTests.EchoOnce(const Client: TWebSocketClient): Boolean;
begin
  Client.SendText(EchoText);
  var Msg: TWsMessage;
  Result := Client.WaitPeek(Msg, WaitMs);
  if Result then
  begin
    Client.Release;
  end;
end;

class procedure TWsClientTlsServerTests.SkipPeerVerification(const Client: TWebSocketClient);
begin
  var Options := Client.TlsOptions;
  Options.VerifyPeer := False;
  Client.TlsOptions  := Options;
end;

procedure TWsClientTlsServerTests.Setup;
begin
  FCertificate := TWsTaurusTestCertificate.Create;
end;

procedure TWsClientTlsServerTests.TearDown;
begin
  FreeAndNil(FCertificate);
end;

procedure TWsClientTlsServerTests.Connect_TlsServer_OpensAndEchoes;
begin
  const TlsHandler = FCertificate.CreateServerHandler;
  const Server = TWsTestServer.CreateSecure(TlsHandler);
  const Client = TWsDefaults.CreateClient;
  try
    SkipPeerVerification(Client);

    Client.Connect(Server.Url);

    Assert.IsTrue(Client.IsOpen);
    Assert.IsTrue(EchoOnce(Client));
  finally
    Client.Free;
    Server.Free;
  end;
end;

procedure TWsClientTlsServerTests.Connect_SelfSignedCertificateWithVerifyPeer_RaisesTransportError;
begin
  const TlsHandler = FCertificate.CreateServerHandler;
  const Server = TWsTestServer.CreateSecure(TlsHandler);
  const Client = TWsDefaults.CreateClient;
  try
    Assert.WillRaise(
      procedure
      begin
        Client.Connect(Server.Url);
      end,
      EWebSocketTransportError);

    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
    Server.Free;
  end;
end;

procedure TWsClientTlsServerTests.Connect_WatchdogFiresAfterUpgradeRead_RaisesHandshakeTimeout;
begin
  const TlsHandler = FCertificate.CreateServerHandler;
  const Server = TWsTestServer.CreateSecure(TlsHandler);
  const TaurusFactory: IWsTlsFactory = TWsDefaults.TlsFactory;
  const Delayed = TWsDelayedTlsFactory.Create(TaurusFactory, NoDelayMs, StalledReadMs);
  const Factory: IWsTlsFactory = Delayed;
  const Client = TWsDefaults.CreateClient(Factory);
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
  end;
end;

procedure TWsClientTlsServerTests.SendBinary_ServerStopsReading_RaisesAfterSendTimeout;
begin
  const TlsHandler = FCertificate.CreateServerHandler;
  const Server = TWsStalledServer.CreateSecure(TlsHandler);
  try
    TWsStallScenario.AssertSendRaisesAfterSendTimeout(Server);
  finally
    Server.Free;
  end;
end;

procedure TWsClientTlsServerTests.Destroy_ServerStopsReading_ReturnsWithinCloseTimeout;
begin
  const TlsHandler = FCertificate.CreateServerHandler;
  const Server = TWsStalledServer.CreateSecure(TlsHandler);
  try
    TWsStallScenario.AssertDestroyReturnsWithinCloseTimeout(Server);
  finally
    Server.Free;
  end;
end;

end.
