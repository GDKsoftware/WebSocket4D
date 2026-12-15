unit WebSocket4D.Zstd.Loader.Test;

interface

uses
  DUnitX.TestFramework,
  WebSocket4D.Types;

type
  /// libzstd is loaded once per process, so Setup unloads it: every test starts from the same
  /// state whatever ran before, and a missing-library test cannot pass on a cached load.
  [TestFixture]
  TWsZstdLoaderTests = class
  private
    procedure PointAtMissingFolder;
    function EnsureErrorMessage: string;

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Ensure_LibraryMissing_RaisesCompressionLibraryError;

    [Test]
    procedure Ensure_LibraryMissing_NamesLibraryAndFolder;

    [Test]
    procedure Ensure_LibraryPresent_DoesNotRaise;

    [Test]
    procedure Ensure_CalledTwice_DoesNotRaise;

    [Test]
    [TestCase('FromUrl', 'ws://127.0.0.1:1/?v=10&compress=zstd-stream,None')]
    [TestCase('FromProperty', 'ws://127.0.0.1:1/,ZstdStream')]
    procedure ClientConnect_LibraryMissing_RaisesBeforeNetworkAndStaysClosed(const Url: string; const Compression: TWsTransportCompression);
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  WebSocket4D.Exceptions,
  WebSocket4D.Client,
  WebSocket4D.Zstd.Loader,
  WebSocket4D.Defaults;

const
  MissingFolderName = 'WebSocket4D.NoZstd';
  DefaultFolder     = '';
  LibraryBaseName   = 'libzstd';
  LibraryVersion    = 1;
  GuardMessage      = 'The libzstd gate must fail Connect before any network I/O';

{ TWsZstdLoaderTests }

procedure TWsZstdLoaderTests.Setup;
begin
  TWsZstdLoader.Unload;
end;

procedure TWsZstdLoaderTests.TearDown;
begin
  TWsZstdLoader.LibraryFolder := DefaultFolder;
  TWsZstdLoader.Unload;
end;

procedure TWsZstdLoaderTests.PointAtMissingFolder;
begin
  const TempFolder = TPath.GetTempPath;
  const MissingFolder = TPath.Combine(TempFolder, MissingFolderName);
  TWsZstdLoader.LibraryFolder := MissingFolder;
end;

function TWsZstdLoaderTests.EnsureErrorMessage: string;
begin
  Result := '';
  try
    TWsZstdLoader.Ensure(TWsDefaults.Platform.Libraries);
  except
    on E: EWebSocketCompressionLibraryError do
      Result := E.Message;
  end;
end;

procedure TWsZstdLoaderTests.Ensure_LibraryMissing_RaisesCompressionLibraryError;
begin
  PointAtMissingFolder;

  Assert.WillRaise(
    procedure
    begin
      TWsZstdLoader.Ensure(TWsDefaults.Platform.Libraries);
    end,
    EWebSocketCompressionLibraryError);
end;

procedure TWsZstdLoaderTests.Ensure_LibraryMissing_NamesLibraryAndFolder;
begin
  PointAtMissingFolder;

  const Message = EnsureErrorMessage;
  const LibraryName = TWsDefaults.Platform.Libraries.SharedLibraryName(LibraryBaseName, LibraryVersion);

  Assert.Contains(Message, LibraryName);
  Assert.Contains(Message, MissingFolderName);
end;

procedure TWsZstdLoaderTests.Ensure_LibraryPresent_DoesNotRaise;
begin
  Assert.WillNotRaise(
    procedure
    begin
      TWsZstdLoader.Ensure(TWsDefaults.Platform.Libraries);
    end);
end;

procedure TWsZstdLoaderTests.Ensure_CalledTwice_DoesNotRaise;
begin
  TWsZstdLoader.Ensure(TWsDefaults.Platform.Libraries);

  Assert.WillNotRaise(
    procedure
    begin
      TWsZstdLoader.Ensure(TWsDefaults.Platform.Libraries);
    end);
end;

procedure TWsZstdLoaderTests.ClientConnect_LibraryMissing_RaisesBeforeNetworkAndStaysClosed(const Url: string; const Compression: TWsTransportCompression);
begin
  PointAtMissingFolder;
  const Client = TWsDefaults.CreateClient;
  try
    Client.TransportCompression := Compression;

    Assert.WillRaise(
      procedure
      begin
        Client.Connect(Url);
      end,
      EWebSocketCompressionLibraryError,
      GuardMessage);

    Assert.AreEqual<TWsState>(TWsState.Closed, Client.State);
  finally
    Client.Free;
  end;
end;

end.
