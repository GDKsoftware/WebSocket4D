unit WebSocket4D.Inflater;

interface

uses
  System.SysUtils,
  System.ZLib;

type
  /// Streaming inflater writing straight into a growable output buffer.
  /// WindowBits 15 = zlib framing (Discord compress=zlib-stream);
  /// WindowBits -15 = raw deflate (permessage-deflate, RFC 7692).
  TWsInflater = class
  private
    FStream: z_stream;

    procedure CheckResult(const ZResult: Integer);

  public
    constructor Create(const WindowBits: Integer);
    destructor Destroy; override;

    procedure Reset;
    procedure Inflate(const Source: PByte; const Count: Integer; var Buffer: TBytes; var Len: Integer; const MaxLen: Integer);
  end;

implementation

uses
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.OutputBuffer;

const
  InflateFailedMessage = 'Inflate failed with zlib error %d';

{ TWsInflater }

constructor TWsInflater.Create(const WindowBits: Integer);
begin
  inherited Create;
  FillChar(FStream, SizeOf(FStream), 0);
  const ZResult = inflateInit2(FStream, WindowBits);
  const IsInitialized = (ZResult = Z_OK);
  if not IsInitialized then
    raise EWebSocketError.CreateFmt(InflateFailedMessage, [ZResult]);
end;

destructor TWsInflater.Destroy;
begin
  inflateEnd(FStream);
  inherited;
end;

procedure TWsInflater.Reset;
begin
  inflateReset(FStream);
end;

procedure TWsInflater.Inflate(const Source: PByte; const Count: Integer; var Buffer: TBytes; var Len: Integer; const MaxLen: Integer);
begin
  FStream.next_in  := Source;
  FStream.avail_in := Count;

  repeat
    TWsOutputBuffer.EnsureFreeSpace(Buffer, Len, Count);

    const OutputSpace = TWsOutputBuffer.WritableCount(Buffer, Len, MaxLen);
    FStream.next_out  := @Buffer[Len];
    FStream.avail_out := Cardinal(OutputSpace);
    const ZResult = System.ZLib.inflate(FStream, Z_SYNC_FLUSH);
    Inc(Len, OutputSpace - Integer(FStream.avail_out));
    TWsOutputBuffer.GuardMaxLen(Len, MaxLen);

    const IsStreamEnd = (ZResult = Z_STREAM_END);
    const IsStalled = (ZResult = Z_BUF_ERROR);
    if IsStreamEnd then
    begin
      inflateReset(FStream);
    end
    else if IsStalled then
    begin
      Break;
    end
    else
    begin
      CheckResult(ZResult);
    end;
  until (FStream.avail_in = 0) and (FStream.avail_out > 0);
end;

procedure TWsInflater.CheckResult(const ZResult: Integer);
begin
  const IsError = (ZResult < 0);
  if IsError then
    raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.InvalidPayload, InflateFailedMessage, [ZResult]);
end;

end.
