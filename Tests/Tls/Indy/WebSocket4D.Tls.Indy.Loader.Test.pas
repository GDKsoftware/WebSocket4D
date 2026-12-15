unit WebSocket4D.Tls.Indy.Loader.Test;

interface

uses
  DUnitX.TestFramework;

type
  /// OpenSSL is loaded once per process, so Setup unloads it: every test starts from the same
  /// state whatever ran before, and a missing-library test cannot pass on a cached load.
  [TestFixture]
  TWsIndyLoaderTests = class
  private
    procedure PointAtMissingFolder;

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
    procedure ClientConnect_LibraryMissing_RaisesAndStaysClosed;
  end;

implementation

uses
  System.IOUtils,
  IdSSLOpenSSL,
  IdSSLOpenSSLHeaders,
  WebSocket4D.Types,
  WebSocket4D.Defaults,
  WebSocket4D.Exceptions,
  WebSocket4D.Client,
  WebSocket4D.Tls.Indy.Loader;

const
  MissingFolderName = 'WebSocket4D.NoOpenSsl';
  DefaultFolder     = '';
  UnreachableUrl    = 'wss://127.0.0.1:1';
  GuardMessage      = 'The library gate must fail Connect before any network I/O';

procedure TWsIndyLoaderTests.Setup;
begin
  UnLoadOpenSSLLibrary;
end;

procedure TWsIndyLoaderTests.TearDown;
begin
  IdOpenSSLSetLibPath(DefaultFolder);
end;

procedure TWsIndyLoaderTests.PointAtMissingFolder;
begin
  const TempFolder = TPath.GetTempPath;
  const MissingFolder = TPath.Combine(TempFolder, MissingFolderName);
  IdOpenSSLSetLibPath(MissingFolder);
end;

procedure TWsIndyLoaderTests.Ensure_LibraryMissing_RaisesTlsLibraryError;
begin
  PointAtMissingFolder;

  Assert.WillRaise(
    procedure
    begin
      TWsIndyLoader.Ensure;
    end,
    EWebSocketTlsLibraryError);
end;

procedure TWsIndyLoaderTests.Ensure_LibraryPresent_DoesNotRaise;
begin
  Assert.WillNotRaise(
    procedure
    begin
      TWsIndyLoader.Ensure;
    end);
end;

procedure TWsIndyLoaderTests.ClientConnect_LibraryMissing_RaisesAndStaysClosed;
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
