unit WebSocket4D.Reader.Types;

interface

uses
  WebSocket4D.Types;

type
  TWsControlFrameEvent = procedure(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer) of object;

  TWsReaderOptions = record
    MaxMessageSize: Integer;
    ValidateUtf8: Boolean;
    TransportCompression: TWsTransportCompression;
    MaxZstdWindowLog: Integer;
    Deflate: TWsDeflateParams;
  end;

implementation

end.
