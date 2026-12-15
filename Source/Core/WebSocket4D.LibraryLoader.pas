unit WebSocket4D.LibraryLoader;

interface

type
  /// Loads shared libraries such as libzstd. It is part of IWsPlatform (IWsPlatform.Libraries)
  /// and declared here so that Core code can load a library without depending on the
  /// platform layer.
  IWsLibraryLoader = interface
    ['{5B2E8D14-6A3F-4C97-B1E0-7F4D2A9C8E35}']
    /// The file name the OS uses for a shared library: libzstd.dll on Windows,
    /// libzstd.so.1 on Linux, for BaseName 'libzstd' and MajorVersion 1.
    function SharedLibraryName(const BaseName: string; const MajorVersion: Integer): string;
    /// Loads a shared library. Returns 0 on failure, with the OS's reason in ErrorText.
    function LoadLibrary(const Path: string; out ErrorText: string): HMODULE;
    /// The address of an export, or nil if the library has no such export.
    function GetExport(const Module: HMODULE; const ExportName: string): Pointer;
    procedure FreeLibrary(const Module: HMODULE);
  end;

implementation

end.
