unit WebSocket4D.Mask.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsMaskTests = class
  public
    [Test]
    procedure CopyMasked_AllLengthsUpTo100_MatchesScalarReference;

    [Test]
    procedure CopyMasked_InPlaceTwice_RestoresInput;
  end;

implementation

uses
  System.SysUtils,
  WebSocket4D.Mask;

const
  MaxLength     = 100;
  ReferenceKey  = Cardinal($11223344);
  RoundTripKey  = Cardinal($DEADBEEF);
  RoundTripText = 'The quick brown fox jumps over the lazy dog, twice over.';
  MismatchFormat = 'len %d, index %d';

procedure TWsMaskTests.CopyMasked_AllLengthsUpTo100_MatchesScalarReference;
begin
  const KeyBytes: TBytes = [$44, $33, $22, $11];
  var Source: TBytes;
  SetLength(Source, MaxLength);
  for var Offset := 0 to High(Source) do
  begin
    Source[Offset] := Byte(Offset * 31 + 7);
  end;

  for var Len := 0 to MaxLength do
  begin
    var Actual: TBytes;
    SetLength(Actual, Len + 1);
    TWsMask.CopyMasked(PByte(Source), PByte(Actual), Len, ReferenceKey);

    for var Offset := 0 to Len - 1 do
    begin
      const Expected = Source[Offset] xor KeyBytes[Offset and 3];
      const Message = Format(MismatchFormat, [Len, Offset]);
      Assert.AreEqual(Expected, Actual[Offset], Message);
    end;
  end;
end;

procedure TWsMaskTests.CopyMasked_InPlaceTwice_RestoresInput;
begin
  const Original = TEncoding.UTF8.GetBytes(RoundTripText);
  var Data := Copy(Original);

  TWsMask.CopyMasked(PByte(Data), PByte(Data), Length(Data), RoundTripKey);
  TWsMask.CopyMasked(PByte(Data), PByte(Data), Length(Data), RoundTripKey);

  Assert.AreEqual(Original, Data);
end;

end.
