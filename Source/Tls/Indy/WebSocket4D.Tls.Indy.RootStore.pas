unit WebSocket4D.Tls.Indy.RootStore;

interface

uses
  Winapi.Windows,
  IdSSLOpenSSLHeaders;

type
  /// Indy only verifies against RootCertFile. This copies the Windows ROOT
  /// certificate store into the OpenSSL context, so peer verification works
  /// without shipping a CA bundle. The functions it calls are bound by
  /// TWsIndyLoader.Ensure before any session exists.
  TWsIndyRootStore = class
  private
    class procedure AddCertificates(const SystemStore: HCERTSTORE; const Target: PX509_STORE); static;
    class procedure AddCertificate(const Certificate: PCCERT_CONTEXT; const Target: PX509_STORE); static;

  public
    class procedure LoadInto(const Context: PSSL_CTX); static;
  end;

implementation

uses
  WebSocket4D.Exceptions,
  WebSocket4D.Tls.Indy.Loader;

const
  RootStoreName    = 'ROOT';
  NoProvider       = 0;
  NoCloseFlags     = 0;
  RootStoreMessage = 'Cannot read the Windows root certificate store';

{ TWsIndyRootStore }

class procedure TWsIndyRootStore.LoadInto(const Context: PSSL_CTX);
begin
  const GetCertStore    = TWsIndyLoader.GetCertStore;
  const OpenSystemStore = TWsIndyLoader.OpenSystemStore;
  const CloseStore      = TWsIndyLoader.CloseStore;

  const Target = GetCertStore(Context);
  const SystemStore = OpenSystemStore(NoProvider, RootStoreName);
  if not Assigned(SystemStore) then
    raise EWebSocketTransportError.Create(RootStoreMessage);

  try
    AddCertificates(SystemStore, Target);
  finally
    CloseStore(SystemStore, NoCloseFlags);
  end;
  ERR_clear_error;
end;

class procedure TWsIndyRootStore.AddCertificates(const SystemStore: HCERTSTORE; const Target: PX509_STORE);
begin
  const EnumCertificates = TWsIndyLoader.EnumCertificates;
  var Certificate := EnumCertificates(SystemStore, nil);
  while Assigned(Certificate) do
  begin
    AddCertificate(Certificate, Target);
    Certificate := EnumCertificates(SystemStore, Certificate);
  end;
end;

class procedure TWsIndyRootStore.AddCertificate(const Certificate: PCCERT_CONTEXT; const Target: PX509_STORE);
begin
  var Encoded := Certificate.pbCertEncoded;
  const X509 = d2i_X509(nil, @Encoded, Certificate.cbCertEncoded);
  if not Assigned(X509) then
    Exit;

  // X509_STORE_add_cert takes its own reference; duplicates fail harmlessly.
  X509_STORE_add_cert(Target, X509);
  X509_free(X509);
end;

end.
