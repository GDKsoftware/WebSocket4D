unit WebSocket4D.FrameHeader.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsFrameHeaderTests = class
  public
    [Test]
    [TestCase('Len7', '5')]
    [TestCase('Len125', '125')]
    [TestCase('Len16Min', '126')]
    [TestCase('Len16Max', '65535')]
    [TestCase('Len64', '65536')]
    [TestCase('Len64Large', '5000000000')]
    procedure EncodeMasked_ThenDecode_RoundTripsLength(const PayloadLen: UInt64);

    [Test]
    procedure TryDecode_IncompleteHeader_ReturnsFalse;

    [Test]
    procedure TryDecode_ServerTextFrame_ReadsFlags;

    [Test]
    procedure TryDecode_LengthWithTopBitSet_FlagsInvalidLength;
  end;

implementation

uses
  System.SysUtils,
  WebSocket4D.FrameHeader;

const
  BinaryOpcode = 2;
  TextOpcode   = 1;

type
  // A named type: Delphi 11 does not accept an array type in an inline variable declaration.
  THeaderBuffer = array[0..TWsFrameHeader.MaxHeaderLen - 1] of Byte;

procedure TWsFrameHeaderTests.EncodeMasked_ThenDecode_RoundTripsLength(const PayloadLen: UInt64);
begin
  var Buffer: THeaderBuffer;
  const MaskKey = Cardinal($A1B2C3D4);

  const Written = TWsFrameHeader.EncodeMasked(@Buffer[0], BinaryOpcode, True, True, PayloadLen, MaskKey);
  var Header: TWsFrameHeader;
  const IsDecoded = TWsFrameHeader.TryDecode(@Buffer[0], Written, Header);

  Assert.IsTrue(IsDecoded);
  Assert.AreEqual(PayloadLen, Header.PayloadLen);
  Assert.AreEqual(Written, Header.HeaderLen);
  Assert.AreEqual(MaskKey, Header.MaskKey);
  Assert.IsTrue(Header.Fin and Header.Rsv1 and Header.Masked);
  Assert.AreEqual(BinaryOpcode, Header.Opcode);
end;

procedure TWsFrameHeaderTests.TryDecode_IncompleteHeader_ReturnsFalse;
begin
  const Bytes: TBytes = [$82, 127, 0, 0, 0, 0, 0, 1];

  var Header: TWsFrameHeader;
  const IsDecoded = TWsFrameHeader.TryDecode(@Bytes[0], Length(Bytes), Header);

  Assert.IsFalse(IsDecoded);
end;

procedure TWsFrameHeaderTests.TryDecode_ServerTextFrame_ReadsFlags;
begin
  const Bytes: TBytes = [$01, 126, $01, $00];

  var Header: TWsFrameHeader;
  const IsDecoded = TWsFrameHeader.TryDecode(@Bytes[0], Length(Bytes), Header);

  Assert.IsTrue(IsDecoded);
  Assert.IsFalse(Header.Fin);
  Assert.IsFalse(Header.Masked);
  Assert.AreEqual(TextOpcode, Header.Opcode);
  Assert.AreEqual(UInt64(256), Header.PayloadLen);
  Assert.AreEqual(4, Header.HeaderLen);
end;

procedure TWsFrameHeaderTests.TryDecode_LengthWithTopBitSet_FlagsInvalidLength;
begin
  const Bytes: TBytes = [$82, $7F, $80, $00, $00, $00, $00, $00, $00, $00];

  var Header: TWsFrameHeader;
  const IsDecoded = TWsFrameHeader.TryDecode(PByte(Bytes), Length(Bytes), Header);

  Assert.IsTrue(IsDecoded);
  Assert.IsFalse(Header.IsLengthValid);
end;

end.
