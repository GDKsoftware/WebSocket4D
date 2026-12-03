unit WebSocket4D.Deflater.Types;

interface

type
  /// Payload points into the deflater's internal buffer and is valid until the
  /// next Deflate call.
  TWsDeflated = record
    Payload: PByte;
    Len: Integer;
  end;

implementation

end.
