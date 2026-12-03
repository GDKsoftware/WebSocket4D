unit WebSocket4D.Tls.Types;

{$SCOPEDENUMS ON}

interface

type
  TWsTlsOptions = record
    VerifyPeer: Boolean;
  end;

  TWsTlsStatus = (Data, WantRead, WantWrite, Closed, Failed);

  TWsTlsIo = record
    Status: TWsTlsStatus;
    Bytes: Integer;
    ErrorCode: Integer;
  end;

implementation

end.
