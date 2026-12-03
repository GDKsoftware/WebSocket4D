unit WebSocket4D.Mask;

{$POINTERMATH ON}

interface

type
  /// RFC 6455 5.3 client-to-server masking. Source and Target may be the same buffer.
  TWsMask = record
    class procedure CopyMasked(const Source: PByte; const Target: PByte; const Len: NativeInt; const MaskKey: Cardinal); static;
  end;

implementation

{ TWsMask }

class procedure TWsMask.CopyMasked(const Source: PByte; const Target: PByte; const Len: NativeInt; const MaskKey: Cardinal);
begin
  // The key is written little-endian into the header, so byte i of a
  // little-endian 64-bit load lines up with key byte (i mod 4).
  const Key64 = UInt64(MaskKey) or (UInt64(MaskKey) shl 32);
  var Input := Source;
  var Output := Target;
  var Remaining := Len;

  while Remaining >= 32 do
  begin
    PUInt64(Output)[0] := PUInt64(Input)[0] xor Key64;
    PUInt64(Output)[1] := PUInt64(Input)[1] xor Key64;
    PUInt64(Output)[2] := PUInt64(Input)[2] xor Key64;
    PUInt64(Output)[3] := PUInt64(Input)[3] xor Key64;
    Inc(Input, 32);
    Inc(Output, 32);
    Dec(Remaining, 32);
  end;

  while Remaining >= 8 do
  begin
    PUInt64(Output)^ := PUInt64(Input)^ xor Key64;
    Inc(Input, 8);
    Inc(Output, 8);
    Dec(Remaining, 8);
  end;

  var Shift := 0;
  while Remaining > 0 do
  begin
    Output^ := Input^ xor Byte(Key64 shr Shift);
    Inc(Shift, 8);
    Inc(Input);
    Inc(Output);
    Dec(Remaining);
  end;
end;

end.
