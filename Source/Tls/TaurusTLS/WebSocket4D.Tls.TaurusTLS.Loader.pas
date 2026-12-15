unit WebSocket4D.Tls.TaurusTLS.Loader;

interface

type
  /// The TaurusTLS backend's library gate, the only place that raises EWebSocketTlsLibraryError for
  /// it. Ensure loads OpenSSL through TaurusTLS and requires 1.1.1 or later: for older versions
  /// TaurusTLS replaces SSL_read_ex/SSL_write_ex with stubs that only fail on the first read, after
  /// Connect has returned. The factory calls it before every session, before any network I/O.
  TWsTaurusLoader = class
  private const
    MinimumVersion = $10101000;

  private
    class procedure LoadOpenSsl; static;
    class procedure GuardVersion; static;
    class function Hint: string; static;
    class procedure RaiseLibraryError(const Reason: string); static;

  public
    class procedure Ensure; static;
  end;

implementation

uses
  System.SysUtils,
  TaurusTLS,
  TaurusTLSLoader,
  TaurusTLSExceptionHandlers,
  TaurusTLSHeaders_crypto,
  WebSocket4D.Exceptions;

const
  TaurusLibraries   = 'libssl / libcrypto (OpenSSL 3: libssl-3-x64.dll / libcrypto-3-x64.dll on Win64, libssl-3.dll / libcrypto-3.dll on Win32, libssl.so.3 / libcrypto.so.3 on Linux)';
  HintFormat        = 'On Windows, put them next to the exe; on Linux, install the OpenSSL 3 package of your distribution. Or set their folder with GetOpenSSLLoader.OpenSSLPath (now: %s)';
  DefaultFolder     = 'not set';
  NotFoundReason    = 'they cannot be found';
  UnsupportedFormat = 'unsupported version (%s)';
  TooOldFormat      = 'version $%.8x is too old, 1.1.1 or later is required';

{ TWsTaurusLoader }

class procedure TWsTaurusLoader.Ensure;
begin
  LoadOpenSsl;
  GuardVersion;
end;

class procedure TWsTaurusLoader.LoadOpenSsl;
begin
  var IsLoaded := False;
  try
    IsLoaded := LoadOpenSSLLibrary;
  except
    on E: ETaurusTLSError do
    begin
      const Reason = Format(UnsupportedFormat, [E.Message]);
      RaiseLibraryError(Reason);
    end;
  end;

  if not IsLoaded then
    RaiseLibraryError(NotFoundReason);
end;

class procedure TWsTaurusLoader.GuardVersion;
begin
  const Version = OpenSSL_version_num;
  const IsSupported = (Version >= MinimumVersion);
  if not IsSupported then
  begin
    const Reason = Format(TooOldFormat, [Version]);
    RaiseLibraryError(Reason);
  end;
end;

class function TWsTaurusLoader.Hint: string;
begin
  const Loader = GetOpenSSLLoader;
  var Folder := Loader.OpenSSLPath;
  if Folder.IsEmpty then
  begin
    Folder := DefaultFolder;
  end;
  Result := Format(HintFormat, [Folder]);
end;

class procedure TWsTaurusLoader.RaiseLibraryError(const Reason: string);
begin
  const LibraryHint = Hint;
  raise EWebSocketTlsLibraryError.Create(TaurusLibraries, Reason, LibraryHint);
end;

end.
