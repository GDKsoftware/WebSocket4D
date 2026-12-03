unit WebSocket4D.Inflater.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Inflater;

type
  [TestFixture]
  TWsInflaterTests = class
  private
    FInflater: TWsInflater;

    class function DeflateWithTail(const Input: TBytes): TBytes; static;

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Inflate_DeflatedMessage_RestoresInput;

    [Test]
    procedure Inflate_CorruptInput_RaisesInvalidPayload;

    [Test]
    procedure Inflate_AboveMaxLen_RaisesTooBig;
  end;

implementation

uses
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.Deflater;

const
  RawWindowBits = -15;
  DeflateLevel  = 6;
  SampleSize    = 10000;
  SmallLimit    = 1000;
  MaxGrowth     = 8;
  BoundMessage  = 'Inflater must not allocate far past MaxLen';

class function TWsInflaterTests.DeflateWithTail(const Input: TBytes): TBytes;
begin
  const Deflater = TWsDeflater.Create(RawWindowBits, DeflateLevel);
  try
    const Deflated = Deflater.Deflate(PByte(Input), Length(Input));
    SetLength(Result, Deflated.Len);
    Move(Deflated.Payload^, Result[0], Deflated.Len);
    Result := Result + [$00, $00, $FF, $FF];
  finally
    Deflater.Free;
  end;
end;

procedure TWsInflaterTests.Setup;
begin
  FInflater := TWsInflater.Create(RawWindowBits);
end;

procedure TWsInflaterTests.TearDown;
begin
  FInflater.Free;
end;

procedure TWsInflaterTests.Inflate_DeflatedMessage_RestoresInput;
begin
  var Input: TBytes;
  SetLength(Input, SampleSize);
  for var Offset := 0 to High(Input) do
  begin
    Input[Offset] := Byte(Offset mod 7);
  end;
  const Compressed = DeflateWithTail(Input);

  var Output: TBytes;
  var OutLen := 0;
  FInflater.Inflate(PByte(Compressed), Length(Compressed), Output, OutLen, MaxInt);

  Assert.AreEqual(SampleSize, OutLen);
  Assert.IsTrue(CompareMem(@Input[0], @Output[0], SampleSize));
end;

procedure TWsInflaterTests.Inflate_CorruptInput_RaisesInvalidPayload;
begin
  const Corrupt: TBytes = [$FF, $FF, $FF, $FF, $FF, $FF];

  var Output: TBytes;
  var OutLen := 0;
  var Raised: EWebSocketProtocolError := nil;
  try
    FInflater.Inflate(PByte(Corrupt), Length(Corrupt), Output, OutLen, MaxInt);
  except
    on E: EWebSocketProtocolError do
      Raised := EWebSocketProtocolError(AcquireExceptionObject);
  end;

  try
    Assert.IsNotNull(Raised);
    Assert.AreEqual(Word(TWsCloseCode.InvalidPayload), Raised.CloseCode);
  finally
    Raised.Free;
  end;
end;

procedure TWsInflaterTests.Inflate_AboveMaxLen_RaisesTooBig;
begin
  var Input: TBytes;
  SetLength(Input, SampleSize);
  const Compressed = DeflateWithTail(Input);

  var Output: TBytes;
  var OutLen := 0;
  var Raised: EWebSocketProtocolError := nil;
  try
    FInflater.Inflate(PByte(Compressed), Length(Compressed), Output, OutLen, SmallLimit);
  except
    on E: EWebSocketProtocolError do
      Raised := EWebSocketProtocolError(AcquireExceptionObject);
  end;

  try
    Assert.IsNotNull(Raised);
    Assert.AreEqual(Word(TWsCloseCode.TooBig), Raised.CloseCode);
    const IsBounded = (Length(Output) <= SmallLimit * MaxGrowth);
    Assert.IsTrue(IsBounded, BoundMessage);
  finally
    Raised.Free;
  end;
end;

end.
