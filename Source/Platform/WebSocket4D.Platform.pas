unit WebSocket4D.Platform;

interface

uses
  WebSocket4D.LibraryLoader,
  WebSocket4D.Socket;

type
  /// Everything the library needs from the operating system: sockets, random bytes and
  /// shared libraries. The client takes it in its constructor, as it takes the TLS factory,
  /// so shared code never decides the platform itself. TWsWindowsPlatform and
  /// TWsLinuxPlatform implement it; TWsDefaults.Platform picks the one the code is
  /// compiled for.
  IWsPlatform = interface(IWsSocketFactory)
    ['{3E9A6C21-7B4D-4F18-A2C5-9D0E8B1F4A67}']
    /// Fills Buffer with Count bytes from the OS CSPRNG (RFC 6455 10.3); raises on failure.
    procedure FillRandom(const Buffer: Pointer; const Count: Integer);
    /// Shared library loading, for TWsZstdLoader.Ensure.
    function Libraries: IWsLibraryLoader;
  end;

implementation

end.
