unit WebSocket4D.OutputBuffer;

interface

uses
  System.SysUtils;

type
  TWsOutputBuffer = record
  private const
    MinFreeSpace = 4096;
    GrowthFactor = 4;

  public
    class procedure EnsureFreeSpace(var Buffer: TBytes; const Len: Integer; const Count: Integer); static;
    class function WritableCount(const Buffer: TBytes; const Len: Integer; const MaxLen: Integer): Integer; static;
    class procedure GuardMaxLen(const Len: Integer; const MaxLen: Integer); static;
  end;

implementation

uses
  System.Math,
  WebSocket4D.Types,
  WebSocket4D.Exceptions;

const
  TooBigMessage = 'Decompressed message exceeds %d bytes';

{ TWsOutputBuffer }

class procedure TWsOutputBuffer.EnsureFreeSpace(var Buffer: TBytes; const Len: Integer; const Count: Integer);
begin
  const FreeSpace = Length(Buffer) - Len;
  const HasRoom = (FreeSpace >= MinFreeSpace);
  if HasRoom then
    Exit;

  const Expected = Len + Max(MinFreeSpace, Count * GrowthFactor);
  const Doubled = Length(Buffer) * 2;
  SetLength(Buffer, Max(Doubled, Expected));
end;

class function TWsOutputBuffer.WritableCount(const Buffer: TBytes; const Len: Integer; const MaxLen: Integer): Integer;
begin
  // Never let a decompressor write more than MaxLen + 1 bytes, so a decompression bomb
  // is rejected before it can allocate past the limit.
  const Allowance = Int64(MaxLen) - Len + 1;
  const FreeSpace = Length(Buffer) - Len;
  Result := Integer(Min(Int64(FreeSpace), Allowance));
end;

class procedure TWsOutputBuffer.GuardMaxLen(const Len: Integer; const MaxLen: Integer);
begin
  const IsTooBig = (Len > MaxLen);
  if IsTooBig then
    raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.TooBig, TooBigMessage, [MaxLen]);
end;

end.
