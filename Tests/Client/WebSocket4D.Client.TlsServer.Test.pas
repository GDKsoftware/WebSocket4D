unit WebSocket4D.Client.TlsServer.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Types,
  WebSocket4D.Client;

type
  /// Client tests against a wss:// test server. The server serves TLS through Indy's
  /// OpenSSL 1.0.2 handler, which exists on Windows only, so the test project lists
  /// this unit for Windows targets only.
  [TestFixture]
  TWsClientTlsServerTests = class
  private
    class function EchoOnce(const Client: TWebSocketClient): Boolean; static;
    class procedure SkipPeerVerification(const Client: TWebSocketClient); static;

  public
    [Test]
    procedure Connect_TlsServer_OpensAndEchoes;

    [Test]
    procedure Connect_WatchdogFiresAfterUpgradeRead_RaisesHandshakeTimeout;
  end;

implementation

uses
  WebSocket4D.Exceptions,
  WebSocket4D.SpscQueue,
  WebSocket4D.Tls.Factory,
  WebSocket4D.Tls.DelayedFactory,
  WebSocket4D.Tls.Indy.TestCertificate,
  WebSocket4D.Defaults,
  WebSocket4D.Client.TestServer;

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

procedure TWsClientTlsServerTests.Connect_TlsServer_OpensAndEchoes;
begin
  const Certificate = TWsIndyTestCertificate.Create;
  const Server = TWsTestServer.CreateSecure(Certificate.CertFile, Certificate.KeyFile);
  const Client = TWsDefaults.CreateClient;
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

procedure TWsClientTlsServerTests.Connect_WatchdogFiresAfterUpgradeRead_RaisesHandshakeTimeout;
begin
  const Certificate = TWsIndyTestCertificate.Create;
  const Server = TWsTestServer.CreateSecure(Certificate.CertFile, Certificate.KeyFile);
  const Inner: IWsTlsFactory = TWsDefaults.TlsFactory;
  const Delayed = TWsDelayedTlsFactory.Create(Inner, NoDelayMs, StalledReadMs);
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
    Certificate.Free;
  end;
end;

end.
