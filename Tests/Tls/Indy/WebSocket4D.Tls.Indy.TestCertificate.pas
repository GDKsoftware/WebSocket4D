unit WebSocket4D.Tls.Indy.TestCertificate;

interface

uses
  System.SysUtils,
  IdSSLOpenSSLHeaders;

type
  EWsTestCertificateError = class(Exception);

  /// A self-signed certificate and its RSA key, generated with OpenSSL into a temporary folder
  /// that Destroy removes. Tests need a TLS server, and generating the pair avoids shipping a
  /// private key in the repository.
  TWsIndyTestCertificate = class
  private const
    KeyBits      = 2048;
    ValidSeconds = 3600;

  private
    FFolder: string;
    FCertFile: string;
    FKeyFile: string;

    class function NewKey: PEVP_PKEY; static;
    class function NewCertificate(const Key: PEVP_PKEY): PX509; static;
    class procedure FillCertificate(const Certificate: PX509; const Key: PEVP_PKEY); static;
    class procedure SetSubject(const Certificate: PX509); static;
    class procedure WriteCertificate(const Certificate: PX509; const FileName: string); static;
    class procedure WriteKey(const Key: PEVP_PKEY; const FileName: string); static;
    class function OpenForWriting(const FileName: string): PBIO; static;
    class procedure Check(const OpenSslResult: Integer; const Operation: string); static;
    procedure Generate;

  public
    constructor Create;
    destructor Destroy; override;

    property CertFile: string read FCertFile;
    property KeyFile: string read FKeyFile;
  end;

implementation

uses
  System.IOUtils,
  WebSocket4D.Tls.Indy.Loader;

const
  FolderFormat     = 'WebSocket4D.TestCertificate.%s';
  CertFileName     = 'cert.pem';
  KeyFileName      = 'key.pem';
  CommonNameField  = 'CN';
  CommonName       = '127.0.0.1';
  WholeString      = -1;
  AppendEntry      = -1;
  NewEntrySet      = 0;
  CertificateV3    = 2;
  SerialNumber     = 1;
  WriteMode        = 'w';
  NoOffsetSeconds  = 0;
  NoPassphrase     = 0;
  FailedMessage    = 'OpenSSL failed to %s for the test certificate';
  OperationKey     = 'generate the key';
  OperationSign    = 'sign the certificate';
  OperationFields  = 'fill in the certificate';
  OperationOpen    = 'open a file';
  OperationWrite   = 'write a PEM file';

{ TWsIndyTestCertificate }

class function TWsIndyTestCertificate.NewKey: PEVP_PKEY;
begin
  Result := EVP_PKEY_new;
  try
    const Rsa = RSA_generate_key(KeyBits, RSA_F4, nil, nil);
    const KeyAssigned = EVP_PKEY_assign_RSA(Result, Rsa);
    Check(KeyAssigned, OperationKey);
  except
    EVP_PKEY_free(Result);
    raise;
  end;
end;

class function TWsIndyTestCertificate.NewCertificate(const Key: PEVP_PKEY): PX509;
begin
  Result := X509_new;
  try
    FillCertificate(Result, Key);
    const Digest = EVP_sha256;
    const Signed = X509_sign(Result, Key, Digest);
    Check(Signed, OperationSign);
  except
    X509_free(Result);
    raise;
  end;
end;

class procedure TWsIndyTestCertificate.FillCertificate(const Certificate: PX509; const Key: PEVP_PKEY);
begin
  const VersionSet = X509_set_version(Certificate, CertificateV3);
  Check(VersionSet, OperationFields);
  const Serial = X509_get_serialNumber(Certificate);
  const SerialSet = ASN1_INTEGER_set(Serial, SerialNumber);
  Check(SerialSet, OperationFields);

  const NotBefore = X509_get_notBefore(Certificate);
  const NotAfter = X509_get_notAfter(Certificate);
  X509_gmtime_adj(NotBefore, NoOffsetSeconds);
  X509_gmtime_adj(NotAfter, ValidSeconds);

  const KeySet = X509_set_pubkey(Certificate, Key);
  Check(KeySet, OperationFields);
  SetSubject(Certificate);
end;

class procedure TWsIndyTestCertificate.SetSubject(const Certificate: PX509);
begin
  const Name = X509_get_subject_name(Certificate);
  const Added = X509_NAME_add_entry_by_txt(Name, CommonNameField, MBSTRING_ASC, CommonName, WholeString, AppendEntry, NewEntrySet);
  Check(Added, OperationFields);
  const IssuerSet = X509_set_issuer_name(Certificate, Name);
  Check(IssuerSet, OperationFields);
end;

class procedure TWsIndyTestCertificate.WriteCertificate(const Certificate: PX509; const FileName: string);
begin
  const Bio = OpenForWriting(FileName);
  try
    const Written = PEM_write_bio_X509(Bio, Certificate);
    Check(Written, OperationWrite);
  finally
    BIO_free(Bio);
  end;
end;

class procedure TWsIndyTestCertificate.WriteKey(const Key: PEVP_PKEY; const FileName: string);
begin
  const Bio = OpenForWriting(FileName);
  try
    const Written = PEM_write_bio_PrivateKey(Bio, Key, nil, nil, NoPassphrase, nil, nil);
    Check(Written, OperationWrite);
  finally
    BIO_free(Bio);
  end;
end;

class function TWsIndyTestCertificate.OpenForWriting(const FileName: string): PBIO;
begin
  const AnsiFileName = AnsiString(FileName);
  Result := BIO_new_file(PAnsiChar(AnsiFileName), WriteMode);
  const IsOpen = Assigned(Result);
  if not IsOpen then
    raise EWsTestCertificateError.CreateFmt(FailedMessage, [OperationOpen]);
end;

class procedure TWsIndyTestCertificate.Check(const OpenSslResult: Integer; const Operation: string);
begin
  const IsFailed = (OpenSslResult <= 0);
  if IsFailed then
    raise EWsTestCertificateError.CreateFmt(FailedMessage, [Operation]);
end;

constructor TWsIndyTestCertificate.Create;
begin
  inherited Create;
  const FolderId = TGUID.NewGuid;
  const FolderName = Format(FolderFormat, [FolderId.ToString]);
  const TempPath = TPath.GetTempPath;
  FFolder   := TPath.Combine(TempPath, FolderName);
  FCertFile := TPath.Combine(FFolder, CertFileName);
  FKeyFile  := TPath.Combine(FFolder, KeyFileName);
  TDirectory.CreateDirectory(FFolder);
  Generate;
end;

destructor TWsIndyTestCertificate.Destroy;
begin
  const HasFolder = (not FFolder.IsEmpty and TDirectory.Exists(FFolder));
  if HasFolder then
  begin
    TDirectory.Delete(FFolder, True);
  end;
  inherited;
end;

procedure TWsIndyTestCertificate.Generate;
begin
  TWsIndyLoader.Ensure;
  const Key = NewKey;
  try
    const Certificate = NewCertificate(Key);
    try
      WriteCertificate(Certificate, FCertFile);
      WriteKey(Key, FKeyFile);
    finally
      X509_free(Certificate);
    end;
  finally
    EVP_PKEY_free(Key);
  end;
end;

end.
