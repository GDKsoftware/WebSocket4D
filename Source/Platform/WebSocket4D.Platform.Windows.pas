unit WebSocket4D.Platform.Windows;

interface

uses
  WebSocket4D.LibraryLoader,
  WebSocket4D.Socket,
  WebSocket4D.Platform;

type
  /// Windows: Winsock sockets, RtlGenRandom, and LoadLibrary. Compile this unit for
  /// Windows targets only; WebSocket4D.Platform.Linux is its Linux counterpart.
  TWsWindowsPlatform = class(TInterfacedObject, IWsSocketFactory, IWsLibraryLoader, IWsPlatform)
  private type
    TGenRandom = function(const Buffer: Pointer; const BufferLength: Cardinal): Boolean; stdcall;

  private class var
    FGenRandom: TGenRandom;

  private
    class function GenRandom: TGenRandom; static;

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
  Winapi.Windows,
  System.SysUtils,
  WebSocket4D.Socket.Winsock;

const
  AdvApiLibrary            = 'advapi32.dll';
  GenRandomExport          = 'SystemFunction036';
  RandomUnavailableMessage = 'No OS random source available for WebSocket mask keys';
  LibraryExtension         = '.dll';

{ TWsWindowsPlatform }

function TWsWindowsPlatform.Wrap(const Handle: TWsSocketHandle): IWsSocket;
begin
  Result := TWsWinsockSocket.Create(Handle);
end;

class function TWsWindowsPlatform.GenRandom: TGenRandom;
begin
  if not Assigned(FGenRandom) then
  begin
    const Module = Winapi.Windows.LoadLibrary(AdvApiLibrary);
    FGenRandom := TGenRandom(Winapi.Windows.GetProcAddress(Module, GenRandomExport));
    if not Assigned(FGenRandom) then
      raise ENotSupportedException.Create(RandomUnavailableMessage);
  end;
  Result := FGenRandom;
end;

procedure TWsWindowsPlatform.FillRandom(const Buffer: Pointer; const Count: Integer);
begin
  const Generate = GenRandom;
  const IsFilled = Generate(Buffer, Count);
  if not IsFilled then
  begin
    RaiseLastOSError;
  end;
end;

function TWsWindowsPlatform.Libraries: IWsLibraryLoader;
begin
  Result := Self;
end;

function TWsWindowsPlatform.SharedLibraryName(const BaseName: string; const MajorVersion: Integer): string;
begin
  // Windows builds carry no version in the file name (the official libzstd.dll).
  Result := BaseName + LibraryExtension;
end;

function TWsWindowsPlatform.LoadLibrary(const Path: string; out ErrorText: string): HMODULE;
begin
  Result := SafeLoadLibrary(Path);
  const IsLoaded = (Result <> 0);
  if IsLoaded then
  begin
    ErrorText := '';
  end
  else
  begin
    ErrorText := SysErrorMessage(GetLastError);
  end;
end;

function TWsWindowsPlatform.GetExport(const Module: HMODULE; const ExportName: string): Pointer;
begin
  Result := Winapi.Windows.GetProcAddress(Module, PChar(ExportName));
end;

procedure TWsWindowsPlatform.FreeLibrary(const Module: HMODULE);
begin
  Winapi.Windows.FreeLibrary(Module);
end;

end.
