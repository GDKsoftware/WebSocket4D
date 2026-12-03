unit WebSocket4D.Tls.Indy.Loader;

interface

uses
  Winapi.Windows,
  IdSSLOpenSSLHeaders;

type
  /// The Indy backend's library gate, the only place that raises EWebSocketTlsLibraryError for it.
  /// Ensure loads libeay32/ssleay32 and binds the OpenSSL and crypt32 functions that the session
  /// and root store call but Indy does not bind. The factory calls it before every session, so an
  /// unusable library fails Connect before any network I/O, never inside Indy's verify callback.
  /// It rebinds on every call: OpenSSL may have been unloaded and loaded again at another address.
  TWsIndyLoader = class
  public type
    TCheckHost = function(const Certificate: PX509;
                          const Name: PAnsiChar;
                          const NameLen: NativeUInt;
                          const Flags: Cardinal;
                          const PeerName: Pointer): Integer; cdecl;
    TCheckIp = function(const Certificate: PX509; const Address: PAnsiChar; const Flags: Cardinal): Integer; cdecl;
    TGetCertStore = function(const Context: PSSL_CTX): PX509_STORE; cdecl;
    TOpenSystemStore = function(const Provider: NativeUInt; const Name: PWideChar): HCERTSTORE; stdcall;
    TEnumCertificates = function(const Store: HCERTSTORE; const Previous: PCCERT_CONTEXT): PCCERT_CONTEXT; stdcall;
    TCloseStore = function(const Store: HCERTSTORE; const Flags: Cardinal): LongBool; stdcall;

  private class var
    FCrypt32: HMODULE;
    FCheckHost: TCheckHost;
    FCheckIp: TCheckIp;
    FGetCertStore: TGetCertStore;
    FOpenSystemStore: TOpenSystemStore;
    FEnumCertificates: TEnumCertificates;
    FCloseStore: TCloseStore;

  private
    class procedure LoadOpenSsl; static;
    class procedure BindFunctions; static;
    class function Crypt32: HMODULE; static;
    class function BindExport(const Module: HMODULE; const ModuleName: string; const ExportName: string): Pointer; static;
    class procedure RaiseLibraryError(const Reason: string); static;

  public
    class procedure Ensure; static;

    class property CheckHost: TCheckHost read FCheckHost;
    class property CheckIp: TCheckIp read FCheckIp;
    class property GetCertStore: TGetCertStore read FGetCertStore;
    class property OpenSystemStore: TOpenSystemStore read FOpenSystemStore;
    class property EnumCertificates: TEnumCertificates read FEnumCertificates;
    class property CloseStore: TCloseStore read FCloseStore;
  end;

implementation

uses
  System.SysUtils,
  IdSSLOpenSSL,
  WebSocket4D.Exceptions;

const
  IndyLibraries         = 'libeay32.dll / ssleay32.dll (OpenSSL 1.0.2)';
  IndyHint              = 'Put them next to the exe or set their folder with IdOpenSSLSetLibPath';
  NotLoadedReason       = 'they cannot be loaded';
  NotLoadedDetailFormat = 'they cannot be loaded (%s)';
  MissingExportFormat   = '%s has no %s';
  LibEayName            = 'libeay32.dll';
  SslEayName            = 'ssleay32.dll';
  Crypt32Name           = 'crypt32.dll';
  CheckHostExport       = 'X509_check_host';
  CheckIpExport         = 'X509_check_ip_asc';
  GetCertStoreExport    = 'SSL_CTX_get_cert_store';
  OpenSystemStoreExport = 'CertOpenSystemStoreW';
  EnumCertsExport       = 'CertEnumCertificatesInStore';
  CloseStoreExport      = 'CertCloseStore';

{ TWsIndyLoader }

class procedure TWsIndyLoader.Ensure;
begin
  LoadOpenSsl;
  BindFunctions;
end;

class procedure TWsIndyLoader.LoadOpenSsl;
begin
  const IsLoaded = LoadOpenSSLLibrary;
  if IsLoaded then
    Exit;

  const Details = WhichFailedToLoad;
  const HasDetails = not Details.IsEmpty;
  if HasDetails then
  begin
    const Reason = Format(NotLoadedDetailFormat, [Details]);
    RaiseLibraryError(Reason);
  end
  else
  begin
    RaiseLibraryError(NotLoadedReason);
  end;
end;

class procedure TWsIndyLoader.BindFunctions;
begin
  const CryptoLibrary = GetCryptLibHandle;
  const SslLibrary    = GetSSLLibHandle;
  const CryptLibrary  = Crypt32;

  @FCheckHost        := BindExport(CryptoLibrary, LibEayName, CheckHostExport);
  @FCheckIp          := BindExport(CryptoLibrary, LibEayName, CheckIpExport);
  @FGetCertStore     := BindExport(SslLibrary, SslEayName, GetCertStoreExport);
  @FOpenSystemStore  := BindExport(CryptLibrary, Crypt32Name, OpenSystemStoreExport);
  @FEnumCertificates := BindExport(CryptLibrary, Crypt32Name, EnumCertsExport);
  @FCloseStore       := BindExport(CryptLibrary, Crypt32Name, CloseStoreExport);
end;

class function TWsIndyLoader.Crypt32: HMODULE;
begin
  const IsLoaded = (FCrypt32 <> 0);
  if not IsLoaded then
  begin
    FCrypt32 := SafeLoadLibrary(Crypt32Name);
  end;
  Result := FCrypt32;
end;

class function TWsIndyLoader.BindExport(const Module: HMODULE; const ModuleName: string; const ExportName: string): Pointer;
begin
  Result := GetProcAddress(Module, PChar(ExportName));
  if not Assigned(Result) then
  begin
    const Reason = Format(MissingExportFormat, [ModuleName, ExportName]);
    RaiseLibraryError(Reason);
  end;
end;

class procedure TWsIndyLoader.RaiseLibraryError(const Reason: string);
begin
  raise EWebSocketTlsLibraryError.Create(IndyLibraries, Reason, IndyHint);
end;

end.
