unit WebSocket4D.Zstd.Loader;

interface

uses
  System.SysUtils,
  System.SyncObjs,
  WebSocket4D.LibraryLoader,
  WebSocket4D.Zstd.Types;

type
  /// The libzstd gate, the only place that raises EWebSocketCompressionLibraryError. Ensure loads
  /// libzstd through the given loader (libzstd.dll on Windows, libzstd.so.1 on Linux) once per
  /// process and binds every function the inflater calls, so a missing library, a missing export
  /// or a too-old version fails Connect before any network I/O. The functions are read only after
  /// Ensure has returned; the lock it takes publishes them to that thread.
  TWsZstdLoader = class
  private const
    MinimumVersion = 10400;
    // zstd.h: version number = major * 100 * 100 + minor * 100 + release.
    MajorScale     = 10000;
    MinorScale     = 100;
    BaseName       = 'libzstd';
    MajorVersion   = 1;

  private class var
    FLock: TCriticalSection;
    FLibraryFolder: string;
    FLibraries: IWsLibraryLoader;
    FModule: HMODULE;
    FIsLoaded: Boolean;
    FVersionNumber: TWsZstdVersionNumber;
    FCreateDContext: TWsZstdCreateDContext;
    FFreeDContext: TWsZstdFreeDContext;
    FResetDContext: TWsZstdResetDContext;
    FSetDContextParameter: TWsZstdDContextSetParameter;
    FDecompressStream: TWsZstdDecompressStream;
    FIsError: TWsZstdIsError;
    FGetErrorCode: TWsZstdGetErrorCode;
    FGetErrorName: TWsZstdGetErrorName;

  private
    class constructor Create;
    class destructor Destroy;

    class procedure LoadModule; static;
    class function LibraryPath: string; static;
    class function LibraryName: string; static;
    class procedure BindFunctions; static;
    class function BindExport(const ExportName: string): Pointer; static;
    class procedure GuardVersion; static;
    class function FormatVersion(const Version: Cardinal): string; static;
    class procedure ReleaseModule; static;
    class procedure RaiseLibraryError(const Reason: string); static;

  public
    /// Libraries is IWsPlatform.Libraries, for example TWsDefaults.Platform.Libraries.
    class procedure Ensure(const Libraries: IWsLibraryLoader); static;
    /// For code that runs after Ensure, such as the inflater: raises instead of calling
    /// into a library that was never loaded.
    class procedure GuardLoaded; static;
    /// Only while no zstd connection is open: the inflaters call into the module directly.
    class procedure Unload; static;

    /// Folder that holds the library; empty uses the system's search order (on Windows the
    /// folder of the exe first, on Linux the dynamic linker's paths).
    /// Read on the next load only.
    class property LibraryFolder: string read FLibraryFolder write FLibraryFolder;

    class property CreateDContext: TWsZstdCreateDContext read FCreateDContext;
    class property FreeDContext: TWsZstdFreeDContext read FFreeDContext;
    class property ResetDContext: TWsZstdResetDContext read FResetDContext;
    class property SetDContextParameter: TWsZstdDContextSetParameter read FSetDContextParameter;
    class property DecompressStream: TWsZstdDecompressStream read FDecompressStream;
    class property IsError: TWsZstdIsError read FIsError;
    class property GetErrorCode: TWsZstdGetErrorCode read FGetErrorCode;
    class property GetErrorName: TWsZstdGetErrorName read FGetErrorName;
  end;

implementation

uses
  System.IOUtils,
  WebSocket4D.Exceptions;

const
  DescriptionFormat      = '%s (zstd 1.4.0 or later)';
  // Two literals: Delphi 11 accepts at most 255 characters in one.
  HintFormat             = 'On Windows, put the official facebook/zstd libzstd.dll, built for the same bitness as the exe, next to the exe; on Linux, install the zstd library package of your distribution (libzstd1 on Debian and Ubuntu). ' +
                           'Or set the folder that holds %s with TWsZstdLoader.LibraryFolder (now: %s)';
  NotLoadedMessage       = 'libzstd is not loaded; TWsZstdLoader.Ensure must run first';
  DefaultFolder          = 'not set';
  NotLoadedFormat        = 'it cannot be loaded from "%s" (%s)';
  MissingExportFormat    = 'it has no %s';
  TooOldFormat           = 'version %s is too old, 1.4.0 or later is required';
  VersionFormat          = '%d.%d.%d';
  VersionNumberExport    = 'ZSTD_versionNumber';
  CreateDContextExport   = 'ZSTD_createDCtx';
  FreeDContextExport     = 'ZSTD_freeDCtx';
  ResetDContextExport    = 'ZSTD_DCtx_reset';
  SetParameterExport     = 'ZSTD_DCtx_setParameter';
  DecompressStreamExport = 'ZSTD_decompressStream';
  IsErrorExport          = 'ZSTD_isError';
  GetErrorCodeExport     = 'ZSTD_getErrorCode';
  GetErrorNameExport     = 'ZSTD_getErrorName';

{ TWsZstdLoader }

class constructor TWsZstdLoader.Create;
begin
  FLock := TCriticalSection.Create;
end;

class destructor TWsZstdLoader.Destroy;
begin
  ReleaseModule;
  FLock.Free;
end;

class procedure TWsZstdLoader.Ensure(const Libraries: IWsLibraryLoader);
begin
  FLock.Enter;
  try
    if FIsLoaded then
      Exit;

    FLibraries := Libraries;
    LoadModule;
    try
      BindFunctions;
      GuardVersion;
    except
      ReleaseModule;
      raise;
    end;
    FIsLoaded := True;
  finally
    FLock.Leave;
  end;
end;

class procedure TWsZstdLoader.GuardLoaded;
begin
  FLock.Enter;
  try
    if not FIsLoaded then
      raise EWebSocketError.Create(NotLoadedMessage);
  finally
    FLock.Leave;
  end;
end;

class procedure TWsZstdLoader.LoadModule;
begin
  const Path = LibraryPath;
  var ErrorText: string;
  FModule := FLibraries.LoadLibrary(Path, ErrorText);
  const IsLoaded = (FModule <> 0);
  if not IsLoaded then
  begin
    const Reason = Format(NotLoadedFormat, [Path, ErrorText]);
    RaiseLibraryError(Reason);
  end;
end;

class function TWsZstdLoader.LibraryName: string;
begin
  Result := FLibraries.SharedLibraryName(BaseName, MajorVersion);
end;

class function TWsZstdLoader.LibraryPath: string;
begin
  if FLibraryFolder.IsEmpty then
  begin
    Result := LibraryName;
  end
  else
  begin
    Result := TPath.Combine(FLibraryFolder, LibraryName);
  end;
end;

class procedure TWsZstdLoader.BindFunctions;
begin
  @FVersionNumber        := BindExport(VersionNumberExport);
  @FCreateDContext       := BindExport(CreateDContextExport);
  @FFreeDContext         := BindExport(FreeDContextExport);
  @FResetDContext        := BindExport(ResetDContextExport);
  @FSetDContextParameter := BindExport(SetParameterExport);
  @FDecompressStream     := BindExport(DecompressStreamExport);
  @FIsError              := BindExport(IsErrorExport);
  @FGetErrorCode         := BindExport(GetErrorCodeExport);
  @FGetErrorName         := BindExport(GetErrorNameExport);
end;

class function TWsZstdLoader.BindExport(const ExportName: string): Pointer;
begin
  Result := FLibraries.GetExport(FModule, ExportName);
  if not Assigned(Result) then
  begin
    const Reason = Format(MissingExportFormat, [ExportName]);
    RaiseLibraryError(Reason);
  end;
end;

class procedure TWsZstdLoader.GuardVersion;
begin
  const Version = FVersionNumber();
  const IsSupported = (Version >= MinimumVersion);
  if not IsSupported then
  begin
    const VersionText = FormatVersion(Version);
    const Reason = Format(TooOldFormat, [VersionText]);
    RaiseLibraryError(Reason);
  end;
end;

class function TWsZstdLoader.FormatVersion(const Version: Cardinal): string;
begin
  const Major   = Version div MajorScale;
  const Minor   = (Version div MinorScale) mod MinorScale;
  const Release = Version mod MinorScale;
  Result := Format(VersionFormat, [Major, Minor, Release]);
end;

class procedure TWsZstdLoader.Unload;
begin
  FLock.Enter;
  try
    ReleaseModule;
  finally
    FLock.Leave;
  end;
end;

class procedure TWsZstdLoader.ReleaseModule;
begin
  FIsLoaded := False;
  FVersionNumber        := nil;
  FCreateDContext       := nil;
  FFreeDContext         := nil;
  FResetDContext        := nil;
  FSetDContextParameter := nil;
  FDecompressStream     := nil;
  FIsError              := nil;
  FGetErrorCode         := nil;
  FGetErrorName         := nil;

  const HasModule = (FModule <> 0);
  if HasModule then
  begin
    FLibraries.FreeLibrary(FModule);
    FModule := 0;
  end;
  FLibraries := nil;
end;

class procedure TWsZstdLoader.RaiseLibraryError(const Reason: string);
begin
  var Folder := FLibraryFolder;
  if Folder.IsEmpty then
  begin
    Folder := DefaultFolder;
  end;
  const Name        = LibraryName;
  const Description = Format(DescriptionFormat, [Name]);
  const Hint        = Format(HintFormat, [Name, Folder]);
  raise EWebSocketCompressionLibraryError.Create(Description, Reason, Hint);
end;

end.
