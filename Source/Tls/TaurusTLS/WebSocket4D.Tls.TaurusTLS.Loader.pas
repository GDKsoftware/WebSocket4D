unit WebSocket4D.Tls.TaurusTLS.Loader;

interface

type
  /// The TaurusTLS backend's library gate, the only place that raises EWebSocketTlsLibraryError for
  /// it. Ensure loads OpenSSL through TaurusTLS's process-wide loader, which accepts OpenSSL 3.0 or
  /// later. The factory calls it before every session, before any network I/O. After a failed load
  /// the next call searches again, so a Connect succeeds once the libraries are in place or
  /// GetOpenSSLLoader.OpenSSLPath points at them.
  TWsTaurusLoader = class
  private
    class procedure FailLoad(const Reason: string); static;
    class function Hint: string; static;

  public
    class procedure Ensure; static;
  end;

implementation

uses
  System.SysUtils,
  TaurusTLSLoader,
  TaurusTLSExceptionHandlers,
  WebSocket4D.Exceptions;

const
  TaurusLibraries = 'libssl / libcrypto (OpenSSL 3: libssl-3-x64.dll / libcrypto-3-x64.dll on Win64, libssl-3.dll / libcrypto-3.dll on Win32, libssl.so.3 / libcrypto.so.3 on Linux)';
  HintFormat      = 'On Windows, put them next to the exe; on Linux, install the OpenSSL 3 package of your distribution. Or set their folder with GetOpenSSLLoader.OpenSSLPath (now: %s)';
  DefaultFolder   = 'not set';
  NotFoundReason  = 'they cannot be found';
  UnusableFormat  = 'they cannot be used (%s)';

{ TWsTaurusLoader }

class procedure TWsTaurusLoader.Ensure;
begin
  const Loader = GetOpenSSLLoader;
  var IsLoaded := False;
  try
    IsLoaded := Loader.Load;
  except
    on E: ETaurusTLSError do
    begin
      const Reason = Format(UnusableFormat, [E.Message]);
      FailLoad(Reason);
    end;
  end;

  if not IsLoaded then
    FailLoad(NotFoundReason);
end;

class procedure TWsTaurusLoader.FailLoad(const Reason: string);
begin
  // TaurusTLS refuses every Load after a failed one until Unload clears that state.
  const Loader = GetOpenSSLLoader;
  Loader.Unload;

  const LibraryHint = Hint;
  raise EWebSocketTlsLibraryError.Create(TaurusLibraries, Reason, LibraryHint);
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

end.
