unit DiscordHello.Scanner;

interface

type
  /// Allocation-free scan for integer fields of a Discord gateway payload.
  /// Top-level keys stop at "d": so keys nested in the event data never match.
  TDiscordScanner = record
  private const
    DataKey: RawByteString = '"d":';
    Digits = ['0'..'9'];

  private
    class function ReadInt(const Text: PByte; const Len: Integer; const Start: Integer): Int64; static;
    class function IsDataKeyAt(const Text: PByte; const Len: Integer; const Position: Integer): Boolean; static;

  public const
    NoValue = -1;

  public
    class function FindTopLevelInt(const Text: PByte; const Len: Integer; const Key: RawByteString): Int64; static;
    class function FindInt(const Text: PByte; const Len: Integer; const Key: RawByteString): Int64; static;
  end;

implementation

uses
  System.SysUtils;

{$POINTERMATH ON}

{ TDiscordScanner }

class function TDiscordScanner.ReadInt(const Text: PByte; const Len: Integer; const Start: Integer): Int64;
begin
  var Position := Start;
  while (Position < Len) and (Text[Position] = Ord(' ')) do
  begin
    Inc(Position);
  end;

  const HasDigit = ((Position < Len) and (AnsiChar(Text[Position]) in Digits));
  if not HasDigit then
    Exit(NoValue);

  Result := 0;
  while (Position < Len) and (AnsiChar(Text[Position]) in Digits) do
  begin
    Result := Result * 10 + (Text[Position] - Ord('0'));
    Inc(Position);
  end;
end;

class function TDiscordScanner.IsDataKeyAt(const Text: PByte; const Len: Integer; const Position: Integer): Boolean;
begin
  const KeyLen = Length(DataKey);
  const Fits = (Position + KeyLen <= Len);
  Result := (Fits and CompareMem(Text + Position, PByte(DataKey), KeyLen));
end;

class function TDiscordScanner.FindTopLevelInt(const Text: PByte; const Len: Integer; const Key: RawByteString): Int64;
begin
  const KeyLen = Length(Key);
  for var Position := 0 to Len - KeyLen do
  begin
    if IsDataKeyAt(Text, Len, Position) then
      Exit(NoValue);

    const IsMatch = CompareMem(Text + Position, PByte(Key), KeyLen);
    if IsMatch then
      Exit(ReadInt(Text, Len, Position + KeyLen));
  end;
  Result := NoValue;
end;

class function TDiscordScanner.FindInt(const Text: PByte; const Len: Integer; const Key: RawByteString): Int64;
begin
  const KeyLen = Length(Key);
  for var Position := 0 to Len - KeyLen do
  begin
    const IsMatch = CompareMem(Text + Position, PByte(Key), KeyLen);
    if IsMatch then
      Exit(ReadInt(Text, Len, Position + KeyLen));
  end;
  Result := NoValue;
end;

end.
