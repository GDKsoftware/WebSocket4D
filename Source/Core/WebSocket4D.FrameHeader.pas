unit WebSocket4D.FrameHeader;

{$POINTERMATH ON}

interface

type
  /// RFC 6455 5.2 base framing header.
  TWsFrameHeader = record
  public const
    MaxHeaderLen = 14;

  public
    Fin: Boolean;
    Rsv1: Boolean;
    Rsv23: Boolean;
    Opcode: Integer;
    Masked: Boolean;
    MaskKey: Cardinal;
    PayloadLen: UInt64;
    /// RFC 6455 5.2: the 64-bit length form must have its most significant bit clear.
    IsLengthValid: Boolean;
    HeaderLen: Integer;

    class function TryDecode(const Bytes: PByte; const Avail: NativeInt; out Header: TWsFrameHeader): Boolean; static;
    class function EncodeMasked(const Target: PByte;
                                const Opcode: Byte;
                                const Fin: Boolean;
                                const Rsv1: Boolean;
                                const PayloadLen: UInt64;
                                const MaskKey: Cardinal): Integer; static;
  end;

implementation

const
  ShortLengthMarker = 126;
  LongLengthMarker  = 127;
  MaxPayloadLength  = UInt64($7FFFFFFFFFFFFFFF);

{ TWsFrameHeader }

class function TWsFrameHeader.TryDecode(const Bytes: PByte; const Avail: NativeInt; out Header: TWsFrameHeader): Boolean;
begin
  const HasBaseHeader = (Avail >= 2);
  if not HasBaseHeader then
    Exit(False);

  const First = Bytes[0];
  const Second = Bytes[1];
  Header.Fin    := (First and $80) <> 0;
  Header.Rsv1   := (First and $40) <> 0;
  Header.Rsv23  := (First and $30) <> 0;
  Header.Opcode := First and $0F;
  Header.Masked := (Second and $80) <> 0;

  var Len: UInt64 := Second and $7F;
  var HeaderLen := 2;
  const IsShortLength = (Len = ShortLengthMarker);
  const IsLongLength = (Len = LongLengthMarker);
  if IsShortLength then
  begin
    const HasShortLength = (Avail >= 4);
    if not HasShortLength then
      Exit(False);
    Len := (UInt64(Bytes[2]) shl 8) or Bytes[3];
    HeaderLen := 4;
  end
  else if IsLongLength then
  begin
    const HasLongLength = (Avail >= 10);
    if not HasLongLength then
      Exit(False);
    Len := (UInt64(Bytes[2]) shl 56) or (UInt64(Bytes[3]) shl 48) or (UInt64(Bytes[4]) shl 40) or
           (UInt64(Bytes[5]) shl 32) or (UInt64(Bytes[6]) shl 24) or (UInt64(Bytes[7]) shl 16) or
           (UInt64(Bytes[8]) shl 8) or UInt64(Bytes[9]);
    HeaderLen := 10;
  end;

  if Header.Masked then
  begin
    const HasMaskKey = (Avail >= HeaderLen + 4);
    if not HasMaskKey then
      Exit(False);
    Header.MaskKey := PCardinal(Bytes + HeaderLen)^;
    Inc(HeaderLen, 4);
  end
  else
  begin
    Header.MaskKey := 0;
  end;

  Header.PayloadLen    := Len;
  Header.IsLengthValid := (Len <= MaxPayloadLength);
  Header.HeaderLen     := HeaderLen;
  Result := True;
end;

class function TWsFrameHeader.EncodeMasked(const Target: PByte;
                                           const Opcode: Byte;
                                           const Fin: Boolean;
                                           const Rsv1: Boolean;
                                           const PayloadLen: UInt64;
                                           const MaskKey: Cardinal): Integer;
begin
  var First := Opcode and $0F;
  if Fin then
  begin
    First := First or $80;
  end;
  if Rsv1 then
  begin
    First := First or $40;
  end;
  Target[0] := First;

  const FitsInSevenBits = (PayloadLen < ShortLengthMarker);
  const FitsInSixteenBits = (PayloadLen <= $FFFF);
  if FitsInSevenBits then
  begin
    Target[1] := $80 or Byte(PayloadLen);
    Result := 2;
  end
  else if FitsInSixteenBits then
  begin
    Target[1] := $80 or ShortLengthMarker;
    Target[2] := Byte(PayloadLen shr 8);
    Target[3] := Byte(PayloadLen);
    Result := 4;
  end
  else
  begin
    Target[1] := $80 or LongLengthMarker;
    for var ByteIndex := 0 to 7 do
    begin
      Target[2 + ByteIndex] := Byte(PayloadLen shr ((7 - ByteIndex) * 8));
    end;
    Result := 10;
  end;

  PCardinal(Target + Result)^ := MaskKey;
  Inc(Result, 4);
end;

end.
