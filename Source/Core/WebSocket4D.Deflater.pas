unit WebSocket4D.Deflater;

interface

uses
  System.SysUtils,
  System.ZLib,
  WebSocket4D.Deflater.Types;

type
  /// Raw deflate for outgoing permessage-deflate messages. RFC 7692 7.2.1: each
  /// message is flushed with Z_SYNC_FLUSH and the trailing 00 00 FF FF removed.
  TWsDeflater = class
  private const
    MemLevel     = 8;
    HeadroomSize = 64;

  private
    FStream: z_stream;
    FOutput: TBytes;

  public
    constructor Create(const WindowBits: Integer; const Level: Integer);
    destructor Destroy; override;

    procedure Reset;
    function Deflate(const Source: PByte; const Count: Integer): TWsDeflated;
  end;

implementation

uses
  WebSocket4D.Exceptions;

const
  DeflateFailedMessage = 'Deflate failed with zlib error %d';
  SyncFlushMarker      = Cardinal($FFFF0000);
  SyncFlushLen         = 4;

{ TWsDeflater }

constructor TWsDeflater.Create(const WindowBits: Integer; const Level: Integer);
begin
  inherited Create;
  FillChar(FStream, SizeOf(FStream), 0);
  const ZResult = deflateInit2(FStream, Level, Z_DEFLATED, WindowBits, MemLevel, Z_DEFAULT_STRATEGY);
  const IsInitialized = (ZResult = Z_OK);
  if not IsInitialized then
    raise EWebSocketError.CreateFmt(DeflateFailedMessage, [ZResult]);
end;

destructor TWsDeflater.Destroy;
begin
  deflateEnd(FStream);
  inherited;
end;

procedure TWsDeflater.Reset;
begin
  deflateReset(FStream);
end;

function TWsDeflater.Deflate(const Source: PByte; const Count: Integer): TWsDeflated;
begin
  const Bound = Count + (Count shr 3) + HeadroomSize;
  const NeedsGrow = (Length(FOutput) < Bound);
  if NeedsGrow then
  begin
    SetLength(FOutput, Bound);
  end;

  FStream.next_in  := Source;
  FStream.avail_in := Count;
  var OutLen := 0;
  repeat
    const IsNearlyFull = (Length(FOutput) - OutLen < HeadroomSize);
    if IsNearlyFull then
    begin
      SetLength(FOutput, Length(FOutput) * 2);
    end;
    FStream.next_out  := @FOutput[OutLen];
    FStream.avail_out := Length(FOutput) - OutLen;
    const ZResult = System.ZLib.deflate(FStream, Z_SYNC_FLUSH);
    const IsFailed = ((ZResult <> Z_OK) and (ZResult <> Z_BUF_ERROR));
    if IsFailed then
      raise EWebSocketError.CreateFmt(DeflateFailedMessage, [ZResult]);
    OutLen := Length(FOutput) - Integer(FStream.avail_out);
  until (FStream.avail_in = 0) and (FStream.avail_out > 0);

  const HasSyncTail = ((OutLen >= SyncFlushLen) and (PCardinal(@FOutput[OutLen - SyncFlushLen])^ = SyncFlushMarker));
  if HasSyncTail then
  begin
    Dec(OutLen, SyncFlushLen);
  end;
  Result.Payload := PByte(FOutput);
  Result.Len     := OutLen;
end;

end.
