unit WebSocket4D.Client.Handshake.Types;

interface

uses
  WebSocket4D.Types;

type
  TWsHandshakeResponse = record
    StatusCode: Integer;
    Protocol: string;
    Deflate: TWsDeflateParams;
  end;

  TWsHeaderField = record
    Name: string;
    Value: string;
  end;

implementation

end.
