unit WebSocket4D.Platform.Linux;

interface

uses
  WebSocket4D.LibraryLoader,
  WebSocket4D.Socket,
  WebSocket4D.Platform;

type
  /// Linux: POSIX sockets, getentropy (glibc 2.25 and later), and dlopen. Compile this
  /// unit for Linux targets only; WebSocket4D.Platform.Windows is its Windows counterpart.
  TWsLinuxPlatform = class(TInterfacedObject, IWsSocketFactory, IWsLibraryLoader, IWsPlatform)
  public
    function Wrap(const Handle: TWsSocketHandle): IWsSocket;
    procedure FillRandom(const Buffer: Pointer; const Count: Integer);
    function Libraries: IWsLibraryLoader;
    function SharedLibraryName(const BaseName: string; const MajorVersion: Integer): string;
    function LoadLibrary(const Path: string; out ErrorText: string): HMODULE;
    function GetExport(const Module: HMODULE; const ExportName: string): Pointer;
    procedure FreeLibrary(const Module: HMODULE);
  end;

implementation

uses
  Posix.Base,
  Posix.Dlfcn,
  System.SysUtils,
  WebSocket4D.Socket.Linux;

const
  // getentropy fills at most 256 bytes per call.
  MaxEntropyRequest = 256;
  EntropyFailed     = -1;
  LibraryExtension  = '.so.';

function getentropy(Buffer: Pointer; Length: NativeUInt): Integer; cdecl;
  external libc name _PU + 'getentropy';

{ TWsLinuxPlatform }

function TWsLinuxPlatform.Wrap(const Handle: TWsSocketHandle): IWsSocket;
begin
  Result := TWsLinuxSocket.Create(Handle);
end;

procedure TWsLinuxPlatform.FillRandom(const Buffer: Pointer; const Count: Integer);
begin
  var Position := PByte(Buffer);
  var Remaining := Count;
  while Remaining > 0 do
  begin
    var Request := Remaining;
    if Request > MaxEntropyRequest then
    begin
      Request := MaxEntropyRequest;
    end;
    const IsFailed = (getentropy(Position, Request) = EntropyFailed);
    if IsFailed then
    begin
      RaiseLastOSError;
    end;
    Inc(Position, Request);
    Dec(Remaining, Request);
  end;
end;

function TWsLinuxPlatform.Libraries: IWsLibraryLoader;
begin
  Result := Self;
end;

function TWsLinuxPlatform.SharedLibraryName(const BaseName: string; const MajorVersion: Integer): string;
begin
  // The runtime package installs the soname, libzstd.so.1; libzstd.so comes only
  // with the development package.
  Result := BaseName + LibraryExtension + MajorVersion.ToString;
end;

function TWsLinuxPlatform.LoadLibrary(const Path: string; out ErrorText: string): HMODULE;
begin
  Result := SafeLoadLibrary(Path);
  const IsLoaded = (Result <> 0);
  if IsLoaded then
  begin
    ErrorText := '';
  end
  else
  begin
    // dlopen does not set errno; dlerror holds the reason.
    ErrorText := string(UTF8String(dlerror));
  end;
end;

function TWsLinuxPlatform.GetExport(const Module: HMODULE; const ExportName: string): Pointer;
begin
  Result := System.SysUtils.GetProcAddress(Module, PChar(ExportName));
end;

procedure TWsLinuxPlatform.FreeLibrary(const Module: HMODULE);
begin
  System.SysUtils.FreeLibrary(Module);
end;

end.
