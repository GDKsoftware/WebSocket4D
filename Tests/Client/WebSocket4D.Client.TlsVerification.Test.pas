unit WebSocket4D.Client.TlsVerification.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Client,
  WebSocket4D.Client.TestServer,
  WebSocket4D.Tls.TaurusTLS.TestCertificate;

type
  /// Certificate verification against a wss:// test server on the loopback address, whose
  /// certificate comes from a certificate authority that every test makes anew. The system's root
  /// certificates do not contain that authority, so only TlsOptions.CaFile makes it trusted.
  [TestFixture]
  TWsClientTlsVerificationTests = class
  private
    FAuthority: TWsTaurusTestCertificate;
    FCertificate: TWsTaurusTestCertificate;
    FServer: TWsTestServer;
    FClient: TWebSocketClient;

    procedure StartServer(const SubjectAltName: string);
    procedure TrustAuthority(const Authority: TWsTaurusTestCertificate);
    procedure AssertConnectIsRefused(const Url: string);

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    [TestCase('HostName', 'DNS:localhost,localhost')]
    [TestCase('IpAddress', 'IP:127.0.0.1,127.0.0.1')]
    procedure Connect_CertificateFromCaFileForHost_Opens(const SubjectAltName: string; const Host: string);

    [Test]
    [TestCase('OtherHostName', 'DNS:other.test,localhost')]
    [TestCase('HostNameForIpAddress', 'DNS:localhost,127.0.0.1')]
    [TestCase('OtherIpAddress', 'IP:127.0.0.2,127.0.0.1')]
    [TestCase('IpAddressForHostName', 'IP:127.0.0.1,localhost')]
    procedure Connect_CertificateFromCaFileForOtherHost_RaisesTransportError(const SubjectAltName: string; const Host: string);

    [Test]
    procedure Connect_AuthorityNotInCaFile_RaisesTransportError;

    [Test]
    procedure Connect_OwnAuthorityWithoutCaFile_RaisesTransportError;

    [Test]
    procedure Connect_CaFileDoesNotExist_RaisesBeforeConnecting;
  end;

implementation

uses
  System.IOUtils,
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.Defaults;

const
  AuthorityName      = 'WebSocket4D test authority';
  OtherAuthorityName = 'WebSocket4D other test authority';
  HostNameEntry      = 'DNS:localhost';
  HostName           = 'localhost';
  MissingFileName    = 'WebSocket4D.NoSuchAuthority.pem';
  UnreachableUrl     = 'wss://127.0.0.1:1';
  GuardMessage       = 'A CaFile that does not exist must fail Connect before any network I/O';

{ TWsClientTlsVerificationTests }

procedure TWsClientTlsVerificationTests.Setup;
begin
  FAuthority := TWsTaurusTestCertificate.CreateAuthority(AuthorityName);
  FClient    := TWsDefaults.CreateClient;
end;

procedure TWsClientTlsVerificationTests.TearDown;
begin
  FreeAndNil(FClient);
  FreeAndNil(FServer);
  FreeAndNil(FCertificate);
  FreeAndNil(FAuthority);
end;

procedure TWsClientTlsVerificationTests.StartServer(const SubjectAltName: string);
begin
  FCertificate := TWsTaurusTestCertificate.CreateIssuedBy(FAuthority, SubjectAltName);
  const TlsHandler = FCertificate.CreateServerHandler;
  FServer := TWsTestServer.CreateSecure(TlsHandler);
end;

procedure TWsClientTlsVerificationTests.TrustAuthority(const Authority: TWsTaurusTestCertificate);
begin
  var Options := FClient.TlsOptions;
  Options.CaFile     := Authority.CertFile;
  FClient.TlsOptions := Options;
end;

procedure TWsClientTlsVerificationTests.AssertConnectIsRefused(const Url: string);
begin
  Assert.WillRaise(
    procedure
    begin
      FClient.Connect(Url);
    end,
    EWebSocketTransportError);

  Assert.AreEqual<TWsState>(TWsState.Closed, FClient.State);
end;

procedure TWsClientTlsVerificationTests.Connect_CertificateFromCaFileForHost_Opens(const SubjectAltName: string; const Host: string);
begin
  StartServer(SubjectAltName);
  TrustAuthority(FAuthority);
  const Url = FServer.UrlFor(Host);

  FClient.Connect(Url);

  Assert.IsTrue(FClient.IsOpen);
end;

procedure TWsClientTlsVerificationTests.Connect_CertificateFromCaFileForOtherHost_RaisesTransportError(const SubjectAltName: string; const Host: string);
begin
  StartServer(SubjectAltName);
  TrustAuthority(FAuthority);
  const Url = FServer.UrlFor(Host);

  AssertConnectIsRefused(Url);
end;

procedure TWsClientTlsVerificationTests.Connect_AuthorityNotInCaFile_RaisesTransportError;
begin
  StartServer(HostNameEntry);
  const OtherAuthority = TWsTaurusTestCertificate.CreateAuthority(OtherAuthorityName);
  try
    TrustAuthority(OtherAuthority);
    const Url = FServer.UrlFor(HostName);

    AssertConnectIsRefused(Url);
  finally
    OtherAuthority.Free;
  end;
end;

procedure TWsClientTlsVerificationTests.Connect_OwnAuthorityWithoutCaFile_RaisesTransportError;
begin
  StartServer(HostNameEntry);
  const Url = FServer.UrlFor(HostName);

  AssertConnectIsRefused(Url);
end;

procedure TWsClientTlsVerificationTests.Connect_CaFileDoesNotExist_RaisesBeforeConnecting;
begin
  const TempPath = TPath.GetTempPath;
  var Options := FClient.TlsOptions;
  Options.CaFile     := TPath.Combine(TempPath, MissingFileName);
  FClient.TlsOptions := Options;

  Assert.WillRaise(
    procedure
    begin
      FClient.Connect(UnreachableUrl);
    end,
    EWebSocketError,
    GuardMessage);

  Assert.AreEqual<TWsState>(TWsState.Closed, FClient.State);
end;

end.
