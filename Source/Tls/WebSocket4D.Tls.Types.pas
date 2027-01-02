unit WebSocket4D.Tls.Types;

{$SCOPEDENUMS ON}

interface

type
  TWsTlsOptions = record
    VerifyPeer: Boolean;
    /// A PEM file with the CA certificates a server certificate may chain to. Empty: the
    /// system's root certificates. A file replaces the system's root certificates, so only
    /// servers with a certificate from those CAs are accepted. Used when VerifyPeer is on.
    CaFile: string;
  end;

  TWsTlsStatus = (Data, WantRead, WantWrite, Closed, Failed);

  TWsTlsIo = record
    Status: TWsTlsStatus;
    Bytes: Integer;
    ErrorCode: Integer;
  end;

implementation

end.
