unit WebSocket4D.Tls.TaurusTLS.Loader.Test;

interface

uses
  DUnitX.TestFramework;

type
  /// OpenSSL is loaded once per process, so Setup unloads it: every test starts from the same
  /// state whatever ran before, and a missing-library test cannot pass on a cached load.
  /// TearDown puts the library folder back, so the fixtures that follow load OpenSSL as usual.
  [TestFixture]
  TWsTaurusLoaderTests = class
  private
    FConfiguredFolder: string;

    procedure PointAtMissingFolder;
    procedure PointAtConfiguredFolder;
    procedure AssertEnsureRaisesLibraryError;

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Ensure_LibraryMissing_RaisesTlsLibraryError;

    [Test]
    procedure Ensure_LibraryPresent_DoesNotRaise;

    [Test]
    procedure Ensure_LibraryFoundAfterFailedLoad_DoesNotRaise;

    [Test]
    procedure ClientConnect_LibraryMissing_RaisesAndStaysClosed;
  end;

implementation

uses
  System.IOUtils,
  TaurusTLSLoader,
  WebSocket4D.Types,
  WebSocket4D.Defaults,
  WebSocket4D.Exceptions,
  WebSocket4D.Client,
  WebSocket4D.Tls.TaurusTLS.Loader;

const
  MissingFolderName = 'WebSocket4D.NoOpenSsl';
  UnreachableUrl    = 'wss://127.0.0.1:1';
  GuardMessage      = 'The library gate must fail Connect before any network I/O';

{ TWsTaurusLoaderTests }

procedure TWsTaurusLoaderTests.Setup;
begin
  const Loader = GetOpenSSLLoader;
  Loader.Unload;
  // While OpenSSL is loaded, OpenSSLPath reports where it was found instead of what was set.
  FConfiguredFolder := Loader.OpenSSLPath;
end;

procedure TWsTaurusLoaderTests.TearDown;
begin
  const Loader = GetOpenSSLLoader;
  Loader.Unload;
  PointAtConfiguredFolder;
end;

procedure TWsTaurusLoaderTests.PointAtMissingFolder;
begin
  const TempFolder = TPath.GetTempPath;
  const Loader = GetOpenSSLLoader;
  Loader.OpenSSLPath := TPath.Combine(TempFolder, MissingFolderName);
end;

procedure TWsTaurusLoaderTests.PointAtConfiguredFolder;
begin
  const Loader = GetOpenSSLLoader;
  Loader.OpenSSLPath := FConfiguredFolder;
end;

procedure TWsTaurusLoaderTests.AssertEnsureRaisesLibraryError;
begin
  Assert.WillRaise(
    procedure
    begin
      TWsTaurusLoader.Ensure;
    end,
    EWebSocketTlsLibraryError);
end;

procedure TWsTaurusLoaderTests.Ensure_LibraryMissing_RaisesTlsLibraryError;
begin
  PointAtMissingFolder;

  AssertEnsureRaisesLibraryError;
end;

procedure TWsTaurusLoaderTests.Ensure_LibraryPresent_DoesNotRaise;
begin
  Assert.WillNotRaise(
    procedure
    begin
      TWsTaurusLoader.Ensure;
    end);
end;

procedure TWsTaurusLoaderTests.Ensure_LibraryFoundAfterFailedLoad_DoesNotRaise;
begin
  PointAtMissingFolder;
  AssertEnsureRaisesLibraryError;

  PointAtConfiguredFolder;

  Assert.WillNotRaise(
    procedure
    begin
      TWsTaurusLoader.Ensure;
    end);
end;

procedure TWsTaurusLoaderTests.ClientConnect_LibraryMissing_RaisesAndStaysClosed;
begin
  PointAtMissingFolder;
  const Client = TWsDefaults.CreateClient;
  try
    Assert.WillRaise(
      procedure
      begin
        Client.Connect(UnreachableUrl);
      end,
      EWebSocketTlsLibraryError,
      GuardMessage);

    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
  end;
end;

end.
