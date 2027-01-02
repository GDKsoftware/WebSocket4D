unit WebSocket4D.Tls.TaurusTLS.TestCertificate;

interface

uses
  System.SysUtils,
  TaurusTLS,
  TaurusTLSHeaders_types;

type
  EWsTestCertificateError = class(Exception);

  /// A certificate and its RSA key, generated with OpenSSL into a temporary folder that Destroy
  /// removes, so no private key is kept in the repository. Create makes a self-signed server
  /// certificate, CreateAuthority a certificate authority with the given name, and CreateIssuedBy
  /// a server certificate that such an authority signs for one subject alternative name in
  /// OpenSSL's notation, such as 'DNS:localhost' or 'IP:127.0.0.1'. An authority must outlive the
  /// certificates it issues.
  TWsTaurusTestCertificate = class
  private const
    ValidSeconds = 3600;

  private
    FFolder: string;
    FCertFile: string;
    FKeyFile: string;
    FKey: PEVP_PKEY;
    FCertificate: PX509;

    class function NewKey: PEVP_PKEY; static;
    class function OpenForWriting(const FileName: string): PBIO; static;
    class procedure Check(const OpenSslResult: Integer; const Operation: string); static;
    procedure Prepare(const CommonName: string; const SerialNumber: Integer);
    procedure CreateFolder;
    procedure FillCertificate(const SerialNumber: Integer);
    procedure SetSubject(const CommonName: string);
    procedure AddExtension(const Nid: Integer; const Value: string);
    procedure SignWith(const Issuer: TWsTaurusTestCertificate);
    procedure Save;
    procedure WriteCertificate;
    procedure WriteKey;

  public
    constructor Create;
    constructor CreateAuthority(const CommonName: string);
    constructor CreateIssuedBy(const Authority: TWsTaurusTestCertificate; const SubjectAltName: string);
    destructor Destroy; override;

    /// A TLS handler that serves this certificate; the server it is given to owns it.
    function CreateServerHandler: TTaurusTLSServerIOHandler;

    property CertFile: string read FCertFile;
    property KeyFile: string read FKeyFile;
  end;

implementation

uses
  System.IOUtils,
  TaurusTLSHeaders_asn1,
  TaurusTLSHeaders_bio,
  TaurusTLSHeaders_evp,
  TaurusTLSHeaders_obj_mac,
  TaurusTLSHeaders_pem,
  TaurusTLSHeaders_x509,
  TaurusTLSHeaders_x509v3,
  WebSocket4D.Tls.TaurusTLS.Loader;

const
  FolderFormat        = 'WebSocket4D.TestCertificate.%s';
  CertFileName        = 'cert.pem';
  KeyFileName         = 'key.pem';
  CommonNameField     = 'CN';
  ServerName          = 'WebSocket4D test server';
  AuthorityConstraint = 'critical,CA:TRUE';
  SelfSignedSerial    = 1;
  IssuedSerial        = 2;
  WholeString         = -1;
  AppendEntry         = -1;
  AppendExtension     = -1;
  NewEntrySet         = 0;
  CertificateV3       = 2;
  WriteMode           = 'w';
  NoOffsetSeconds     = 0;
  NoPassphrase        = 0;
  FailedMessage       = 'OpenSSL failed to %s for the test certificate';
  OperationKey        = 'generate the key';
  OperationSign       = 'sign the certificate';
  OperationFields     = 'fill in the certificate';
  OperationExtension  = 'add an extension';
  OperationOpen       = 'open a file';
  OperationWrite      = 'write a PEM file';

{ TWsTaurusTestCertificate }

class function TWsTaurusTestCertificate.NewKey: PEVP_PKEY;
begin
  // Without further options the key generation context makes a 2048-bit RSA key.
  const Context = EVP_PKEY_CTX_new_id(EVP_PKEY_RSA, nil);
  try
    const Initialized = EVP_PKEY_keygen_init(Context);
    Check(Initialized, OperationKey);
    Result := nil;
    const Generated = EVP_PKEY_keygen(Context, @Result);
    Check(Generated, OperationKey);
  finally
    EVP_PKEY_CTX_free(Context);
  end;
end;

class function TWsTaurusTestCertificate.OpenForWriting(const FileName: string): PBIO;
begin
  const Utf8FileName = UTF8Encode(FileName);
  Result := BIO_new_file(PAnsiChar(Utf8FileName), WriteMode);
  const IsOpen = Assigned(Result);
  if not IsOpen then
    raise EWsTestCertificateError.CreateFmt(FailedMessage, [OperationOpen]);
end;

class procedure TWsTaurusTestCertificate.Check(const OpenSslResult: Integer; const Operation: string);
begin
  const IsFailed = (OpenSslResult <= 0);
  if IsFailed then
    raise EWsTestCertificateError.CreateFmt(FailedMessage, [Operation]);
end;

constructor TWsTaurusTestCertificate.Create;
begin
  inherited Create;
  Prepare(ServerName, SelfSignedSerial);
  SignWith(Self);
  Save;
end;

constructor TWsTaurusTestCertificate.CreateAuthority(const CommonName: string);
begin
  inherited Create;
  Prepare(CommonName, SelfSignedSerial);
  AddExtension(NID_basic_constraints, AuthorityConstraint);
  SignWith(Self);
  Save;
end;

constructor TWsTaurusTestCertificate.CreateIssuedBy(const Authority: TWsTaurusTestCertificate; const SubjectAltName: string);
begin
  inherited Create;
  Prepare(ServerName, IssuedSerial);
  AddExtension(NID_subject_alt_name, SubjectAltName);
  SignWith(Authority);
  Save;
end;

destructor TWsTaurusTestCertificate.Destroy;
begin
  // A constructor that failed before OpenSSL was loaded leaves both handles nil.
  if Assigned(FCertificate) then
  begin
    X509_free(FCertificate);
  end;
  if Assigned(FKey) then
  begin
    EVP_PKEY_free(FKey);
  end;

  const HasFolder = (not FFolder.IsEmpty and TDirectory.Exists(FFolder));
  if HasFolder then
  begin
    TDirectory.Delete(FFolder, True);
  end;
  inherited;
end;

function TWsTaurusTestCertificate.CreateServerHandler: TTaurusTLSServerIOHandler;
begin
  Result := TTaurusTLSServerIOHandler.Create(nil);
  const ServerCertificate = Result.DefaultCert;
  ServerCertificate.PublicKey  := FCertFile;
  ServerCertificate.PrivateKey := FKeyFile;
end;

procedure TWsTaurusTestCertificate.Prepare(const CommonName: string; const SerialNumber: Integer);
begin
  TWsTaurusLoader.Ensure;
  CreateFolder;
  FKey         := NewKey;
  FCertificate := X509_new;
  FillCertificate(SerialNumber);
  SetSubject(CommonName);
end;

procedure TWsTaurusTestCertificate.CreateFolder;
begin
  const FolderId = TGUID.NewGuid;
  const FolderName = Format(FolderFormat, [FolderId.ToString]);
  const TempPath = TPath.GetTempPath;
  FFolder   := TPath.Combine(TempPath, FolderName);
  FCertFile := TPath.Combine(FFolder, CertFileName);
  FKeyFile  := TPath.Combine(FFolder, KeyFileName);
  TDirectory.CreateDirectory(FFolder);
end;

procedure TWsTaurusTestCertificate.FillCertificate(const SerialNumber: Integer);
begin
  const VersionSet = X509_set_version(FCertificate, CertificateV3);
  Check(VersionSet, OperationFields);
  const Serial = X509_get_serialNumber(FCertificate);
  const SerialSet = ASN1_INTEGER_set(Serial, SerialNumber);
  Check(SerialSet, OperationFields);

  const NotBefore = X509_getm_notBefore(FCertificate);
  const NotAfter = X509_getm_notAfter(FCertificate);
  X509_gmtime_adj(NotBefore, NoOffsetSeconds);
  X509_gmtime_adj(NotAfter, ValidSeconds);

  const KeySet = X509_set_pubkey(FCertificate, FKey);
  Check(KeySet, OperationFields);
end;

procedure TWsTaurusTestCertificate.SetSubject(const CommonName: string);
begin
  const AnsiCommonName = AnsiString(CommonName);
  const Name = X509_get_subject_name(FCertificate);
  const Added = X509_NAME_add_entry_by_txt(Name, CommonNameField, MBSTRING_ASC, PByte(PAnsiChar(AnsiCommonName)), WholeString, AppendEntry, NewEntrySet);
  Check(Added, OperationFields);
end;

procedure TWsTaurusTestCertificate.AddExtension(const Nid: Integer; const Value: string);
begin
  const AnsiValue = AnsiString(Value);
  const Extension = X509V3_EXT_conf_nid(nil, nil, Nid, PAnsiChar(AnsiValue));
  const IsCreated = Assigned(Extension);
  if not IsCreated then
    raise EWsTestCertificateError.CreateFmt(FailedMessage, [OperationExtension]);

  try
    const Added = X509_add_ext(FCertificate, Extension, AppendExtension);
    Check(Added, OperationExtension);
  finally
    X509_EXTENSION_free(Extension);
  end;
end;

procedure TWsTaurusTestCertificate.SignWith(const Issuer: TWsTaurusTestCertificate);
begin
  const IssuerName = X509_get_subject_name(Issuer.FCertificate);
  const IssuerSet = X509_set_issuer_name(FCertificate, IssuerName);
  Check(IssuerSet, OperationFields);

  const Digest = EVP_sha256;
  const Signed = X509_sign(FCertificate, Issuer.FKey, Digest);
  Check(Signed, OperationSign);
end;

procedure TWsTaurusTestCertificate.Save;
begin
  WriteCertificate;
  WriteKey;
end;

procedure TWsTaurusTestCertificate.WriteCertificate;
begin
  const Bio = OpenForWriting(FCertFile);
  try
    const Written = PEM_write_bio_X509(Bio, FCertificate);
    Check(Written, OperationWrite);
  finally
    BIO_free(Bio);
  end;
end;

procedure TWsTaurusTestCertificate.WriteKey;
begin
  const Bio = OpenForWriting(FKeyFile);
  try
    const Written = PEM_write_bio_PrivateKey(Bio, FKey, nil, nil, NoPassphrase, nil, nil);
    Check(Written, OperationWrite);
  finally
    BIO_free(Bio);
  end;
end;

end.
