unit WebSocket4D.Zstd.Loader;

interface

uses
  System.SysUtils,
  System.SyncObjs,
  WebSocket4D.Zstd.Types;

type
  /// The libzstd gate, the only place that raises EWebSocketCompressionLibraryError. Ensure loads
  /// libzstd.dll once per process and binds every function the inflater calls, so a missing DLL,
  /// a missing export or a too-old version fails Connect before any network I/O. The functions
  /// are read only after Ensure has returned; the lock it takes publishes them to that thread.
  TWsZstdLoader = class
  private const
    MinimumVersion = 10400;
    // zstd.h: version number = major * 100 * 100 + minor * 100 + release.
    MajorScale     = 10000;
    MinorScale     = 100;

  private class var
    FLock: TCriticalSection;
    FLibraryFolder: string;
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
    class procedure BindFunctions; static;
    class function BindExport(const ExportName: string): Pointer; static;
    class procedure GuardVersion; static;
    class function FormatVersion(const Version: Cardinal): string; static;
    class procedure ReleaseModule; static;
    class procedure RaiseLibraryError(const Reason: string); static;

  public
    class procedure Ensure; static;
    /// Only while no zstd connection is open: the inflaters call into the module directly.
    class procedure Unload; static;

    /// Folder that holds libzstd.dll; empty uses the normal DLL search order (next to the exe).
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
  Winapi.Windows,
  System.IOUtils,
  WebSocket4D.Exceptions;

const
  LibraryName            = 'libzstd.dll';
  LibraryDescription     = 'libzstd.dll (zstd 1.4.0 or later)';
  HintFormat             = 'Put the official facebook/zstd libzstd.dll, built for the same bitness as the exe, next to the exe or set its folder with TWsZstdLoader.LibraryFolder (now: %s)';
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

class procedure TWsZstdLoader.Ensure;
begin
  FLock.Enter;
  try
    if FIsLoaded then
      Exit;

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

class procedure TWsZstdLoader.LoadModule;
begin
  const Path = LibraryPath;
  FModule := SafeLoadLibrary(Path);
  const IsLoaded = (FModule <> 0);
  if not IsLoaded then
  begin
    const LastError = GetLastError;
    const ErrorText = SysErrorMessage(LastError);
    const Reason = Format(NotLoadedFormat, [Path, ErrorText]);
    RaiseLibraryError(Reason);
  end;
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
  Result := GetProcAddress(FModule, PChar(ExportName));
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
    FreeLibrary(FModule);
    FModule := 0;
  end;
end;

class procedure TWsZstdLoader.RaiseLibraryError(const Reason: string);
begin
  var Folder := FLibraryFolder;
  if Folder.IsEmpty then
  begin
    Folder := DefaultFolder;
  end;
  const Hint = Format(HintFormat, [Folder]);
  raise EWebSocketCompressionLibraryError.Create(LibraryDescription, Reason, Hint);
end;

end.
