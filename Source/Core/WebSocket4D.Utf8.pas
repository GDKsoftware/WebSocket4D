unit WebSocket4D.Utf8;

{$POINTERMATH ON}
{$SCOPEDENUMS ON}

interface

uses
  System.SysUtils;

type
  TWsUtf8Scan = (Valid, Invalid, Incomplete);

  /// RFC 3629 strict UTF-8 (no overlongs, no surrogates, max U+10FFFF), as
  /// RFC 6455 8.1 requires for text messages and close reasons.
  TWsUtf8 = record
  private
    class function ScanTail(const Position: PByte; const Remaining: NativeInt): TWsUtf8Scan; static;

  public
    class function IsValid(const Text: PByte; const Len: NativeInt): Boolean; static;
    /// Validates text that may end in the middle of a character, for checking a
    /// message while it arrives. Valid: ValidLen = Len. Incomplete: the bytes from
    /// ValidLen on start a character that can still become valid. Invalid: no
    /// continuation can make the text valid, so the connection can fail at once.
    class function Scan(const Text: PByte; const Len: NativeInt; out ValidLen: NativeInt): TWsUtf8Scan; static;
    class function Decode(const Text: PByte; const Len: Integer): string; static;
  end;

implementation

{ TWsUtf8 }

class function TWsUtf8.IsValid(const Text: PByte; const Len: NativeInt): Boolean;
begin
  var ValidLen: NativeInt;
  const Outcome = Scan(Text, Len, ValidLen);
  Result := (Outcome = TWsUtf8Scan.Valid);
end;

class function TWsUtf8.Scan(const Text: PByte; const Len: NativeInt; out ValidLen: NativeInt): TWsUtf8Scan;
const
  HighBits = UInt64($8080808080808080);
begin
  var Position := Text;
  const Last = Text + Len;

  while Position < Last do
  begin
    while (Last - Position >= 16) and (((PUInt64(Position)[0] or PUInt64(Position + 8)[0]) and HighBits) = 0) do
    begin
      Inc(Position, 16);
    end;
    const IsAtEnd = (Position >= Last);
    if IsAtEnd then
      Break;

    const Lead = Position^;
    const Remaining = Last - Position;
    const IsAscii = (Lead < $80);
    const IsInvalidLead = ((Lead < $C2) or (Lead >= $F5));
    const IsTwoByte = (Lead < $E0);
    const IsThreeByte = (Lead < $F0);
    if IsAscii then
    begin
      Inc(Position);
    end
    else if IsInvalidLead then
    begin
      Exit(TWsUtf8Scan.Invalid);
    end
    else if IsTwoByte then
    begin
      const IsTruncated = (Remaining < 2);
      if IsTruncated then
      begin
        ValidLen := Position - Text;
        Exit(TWsUtf8Scan.Incomplete);
      end;
      const IsBadTail = ((Position[1] and $C0) <> $80);
      if IsBadTail then
        Exit(TWsUtf8Scan.Invalid);
      Inc(Position, 2);
    end
    else if IsThreeByte then
    begin
      const IsTruncated = (Remaining < 3);
      if IsTruncated then
      begin
        ValidLen := Position - Text;
        Exit(ScanTail(Position, Remaining));
      end;
      const Second = Position[1];
      const IsOverlong = ((Lead = $E0) and (Second < $A0));
      const IsSurrogate = ((Lead = $ED) and (Second > $9F));
      const IsBadTail = (((Second and $C0) <> $80) or ((Position[2] and $C0) <> $80));
      if IsOverlong or IsSurrogate or IsBadTail then
        Exit(TWsUtf8Scan.Invalid);
      Inc(Position, 3);
    end
    else
    begin
      const IsTruncated = (Remaining < 4);
      if IsTruncated then
      begin
        ValidLen := Position - Text;
        Exit(ScanTail(Position, Remaining));
      end;
      const Second = Position[1];
      const IsOverlong = ((Lead = $F0) and (Second < $90));
      const IsAboveMax = ((Lead = $F4) and (Second > $8F));
      const IsBadTail = (((Second and $C0) <> $80) or ((Position[2] and $C0) <> $80) or
                         ((Position[3] and $C0) <> $80));
      if IsOverlong or IsAboveMax or IsBadTail then
        Exit(TWsUtf8Scan.Invalid);
      Inc(Position, 4);
    end;
  end;

  ValidLen := Len;
  Result := TWsUtf8Scan.Valid;
end;

class function TWsUtf8.ScanTail(const Position: PByte; const Remaining: NativeInt): TWsUtf8Scan;
begin
  const Lead = Position^;
  const HasSecond = (Remaining >= 2);
  if not HasSecond then
    Exit(TWsUtf8Scan.Incomplete);

  const Second = Position[1];
  const IsOverlong = (((Lead = $E0) and (Second < $A0)) or ((Lead = $F0) and (Second < $90)));
  const IsOutOfRange = (((Lead = $ED) and (Second > $9F)) or ((Lead = $F4) and (Second > $8F)));
  const IsBadSecond = ((Second and $C0) <> $80);
  const IsBadThird = ((Remaining >= 3) and ((Position[2] and $C0) <> $80));
  if IsOverlong or IsOutOfRange or IsBadSecond or IsBadThird then
    Exit(TWsUtf8Scan.Invalid);
  Result := TWsUtf8Scan.Incomplete;
end;

class function TWsUtf8.Decode(const Text: PByte; const Len: Integer): string;
begin
  const IsEmpty = (Len = 0);
  if IsEmpty then
    Exit('');

  SetLength(Result, Len);
  const CharCount = Utf8ToUnicode(PWideChar(Result), Len + 1, PAnsiChar(Text), Len);
  const HasChars = (CharCount > 0);
  if HasChars then
  begin
    SetLength(Result, CharCount - 1);
  end
  else
  begin
    Result := '';
  end;
end;

end.
