unit WebSocket4D.Zstd.TestFactory;

interface

uses
  System.SysUtils;

type
  /// A Discord-style zstd-stream: one zstd frame (level 6), flushed after each message. Generated
  /// with libzstd 1.5.7 (ZSTD_compressStream2 with ZSTD_e_flush). The ack chunk carries no frame
  /// header, so it only decodes with the context the hello chunk left behind.
  TWsZstdTestFactory = record
  public const
    HelloPayload   = '{"op":10,"d":{"heartbeat_interval":41250}}';
    AckPayload     = '{"op":11,"d":null}';
    HelloWindowLog = 21;

  private const
    // RFC 8878 3.1.1.1.2: Window_Descriptor follows the 4-byte magic number and the frame header
    // descriptor; its upper five bits are the exponent, windowLog = 10 + exponent.
    WindowDescriptorOffset = 5;
    WindowLogBase          = 10;
    ExponentShift          = 3;

  public
    class function HelloChunk: TBytes; static;
    class function AckChunk: TBytes; static;
    /// HelloChunk with a frame header that declares a window of 2^WindowLog bytes. The blocks
    /// do not depend on the window, so it decodes to HelloPayload when the window is accepted.
    class function HelloChunkWithWindowLog(const WindowLog: Integer): TBytes; static;
  end;

implementation

{ TWsZstdTestFactory }

class function TWsZstdTestFactory.HelloChunk: TBytes;
begin
  Result := [$28, $B5, $2F, $FD, $00, $58, $50, $01, $00, $7B, $22, $6F, $70, $22, $3A, $31, $30,
             $2C, $22, $64, $22, $3A, $7B, $22, $68, $65, $61, $72, $74, $62, $65, $61, $74, $5F,
             $69, $6E, $74, $65, $72, $76, $61, $6C, $22, $3A, $34, $31, $32, $35, $30, $7D, $7D];
end;

class function TWsZstdTestFactory.HelloChunkWithWindowLog(const WindowLog: Integer): TBytes;
begin
  Result := HelloChunk;
  const Exponent = WindowLog - WindowLogBase;
  Result[WindowDescriptorOffset] := Byte(Exponent shl ExponentShift);
end;

class function TWsZstdTestFactory.AckChunk: TBytes;
begin
  Result := [$90, $00, $00, $7B, $22, $6F, $70, $22, $3A, $31, $31, $2C, $22, $64, $22, $3A, $6E,
             $75, $6C, $6C, $7D];
end;

end.
