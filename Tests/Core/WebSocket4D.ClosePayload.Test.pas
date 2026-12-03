unit WebSocket4D.ClosePayload.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsClosePayloadTests = class
  public
    [Test]
    procedure Encode_ThenDecode_RoundTripsCodeAndReason;

    [Test]
    procedure Decode_Empty_ReturnsNoStatus;

    [Test]
    [TestCase('OneByte', '03')]
    [TestCase('Code999', '03E7')]
    [TestCase('Code1004', '03EC')]
    [TestCase('Code1005', '03ED')]
    [TestCase('Code1006', '03EE')]
    [TestCase('Code1015', '03F7')]
    [TestCase('Code2999', '0BB7')]
    [TestCase('Code5000', '1388')]
    [TestCase('BadReason', '03E8C0AF')]
    procedure Decode_InvalidPayload_RaisesProtocolError(const Hex: string);

    [Test]
    [TestCase('Normal', '1000')]
    [TestCase('TryAgainLater', '1013')]
    [TestCase('Application', '4000')]
    procedure Decode_ValidCode_ReturnsCode(const Code: Integer);

    [Test]
    procedure Encode_ReasonCutInsideCharacter_StaysValidUtf8;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.Utf8,
  WebSocket4D.ClosePayload;

const
  SampleReason     = 'shutting d'#$00F6'wn';
  AsciiPrefixLen   = 122;
  TwoByteCharacter = #$00E9;
  CloseCodeLen     = 2;

procedure TWsClosePayloadTests.Encode_ThenDecode_RoundTripsCodeAndReason;
begin
  const Encoded = TWsClosePayload.Encode(TWsCloseCode.GoingAway, SampleReason);

  const Decoded = TWsClosePayload.Decode(PByte(Encoded), Length(Encoded));

  Assert.AreEqual(Word(TWsCloseCode.GoingAway), Decoded.Code);
  Assert.AreEqual(SampleReason, Decoded.Reason);
end;

procedure TWsClosePayloadTests.Decode_Empty_ReturnsNoStatus;
begin
  const Decoded = TWsClosePayload.Decode(nil, 0);

  Assert.AreEqual(Word(TWsCloseCode.NoStatus), Decoded.Code);
  Assert.AreEqual('', Decoded.Reason);
end;

procedure TWsClosePayloadTests.Decode_InvalidPayload_RaisesProtocolError(const Hex: string);
begin
  var Bytes: TBytes;
  SetLength(Bytes, Hex.Length div 2);
  HexToBin(PChar(Hex), PByte(Bytes), Length(Bytes));

  Assert.WillRaise(
    procedure
    begin
      TWsClosePayload.Decode(PByte(Bytes), Length(Bytes));
    end,
    EWebSocketProtocolError);
end;

procedure TWsClosePayloadTests.Decode_ValidCode_ReturnsCode(const Code: Integer);
begin
  const Encoded = TWsClosePayload.Encode(Code, '');

  const Decoded = TWsClosePayload.Decode(PByte(Encoded), Length(Encoded));

  Assert.AreEqual(Word(Code), Decoded.Code);
end;

procedure TWsClosePayloadTests.Encode_ReasonCutInsideCharacter_StaysValidUtf8;
begin
  const Prefix = StringOfChar('a', AsciiPrefixLen);
  const Reason = Prefix + TwoByteCharacter;

  const Encoded = TWsClosePayload.Encode(TWsCloseCode.Normal, Reason);

  const ReasonLen = Length(Encoded) - CloseCodeLen;
  const IsValid = TWsUtf8.IsValid(@Encoded[CloseCodeLen], ReasonLen);
  Assert.AreEqual<Integer>(AsciiPrefixLen, ReasonLen);
  Assert.IsTrue(IsValid);
end;

end.
