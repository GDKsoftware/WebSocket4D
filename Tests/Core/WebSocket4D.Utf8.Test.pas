unit WebSocket4D.Utf8.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Utf8;

type
  [TestFixture]
  TWsUtf8Tests = class
  private
    class function HexBytes(const Hex: string): TBytes; static;

  public
    [Test]
    [TestCase('Ascii', '48656C6C6F,True')]
    [TestCase('TwoByte', 'C3B6,True')]
    [TestCase('ThreeByte', 'E29C93,True')]
    [TestCase('FourByte', 'F09F9880,True')]
    [TestCase('Overlong', 'C0AF,False')]
    [TestCase('Surrogate', 'EDA080,False')]
    [TestCase('AboveMax', 'F4908080,False')]
    [TestCase('Truncated', 'E29C,False')]
    [TestCase('LoneContinuation', '80,False')]
    procedure IsValid_Sequence_ReturnsExpected(const Hex: string; const Expected: Boolean);

    [Test]
    procedure IsValid_LongAsciiWithTrailingInvalid_ReturnsFalse;

    [Test]
    procedure Decode_MultiByteText_ReturnsString;

    [Test]
    [TestCase('Complete', '41C3B6,3')]
    [TestCase('SplitTwoByte', '41C3,1')]
    [TestCase('SplitThreeByte', 'E29C,0')]
    [TestCase('SplitFourByte', '41F09F98,1')]
    procedure Scan_Text_ReportsValidLength(const Hex: string; const ExpectedValidLen: Integer);

    [Test]
    [TestCase('SplitTwoByte', '41C3,Incomplete')]
    [TestCase('SplitFourByte', 'F09F,Incomplete')]
    [TestCase('Complete', 'E29C93,Valid')]
    [TestCase('AboveMaxPrefix', 'F490,Invalid')]
    [TestCase('SurrogatePrefix', 'EDA0,Invalid')]
    [TestCase('OverlongPrefix', 'E080,Invalid')]
    [TestCase('BadContinuation', 'E241,Invalid')]
    [TestCase('InvalidLead', 'C0,Invalid')]
    procedure Scan_Text_ReturnsOutcome(const Hex: string; const Expected: TWsUtf8Scan);
  end;

implementation

uses
  System.Classes;

const
  AsciiRunLength = 1000;
  SampleText     = 'w'#$00F6'rld '#$2713;

class function TWsUtf8Tests.HexBytes(const Hex: string): TBytes;
begin
  SetLength(Result, Hex.Length div 2);
  HexToBin(PChar(Hex), PByte(Result), Length(Result));
end;

procedure TWsUtf8Tests.IsValid_Sequence_ReturnsExpected(const Hex: string; const Expected: Boolean);
begin
  const Bytes = HexBytes(Hex);

  const Actual = TWsUtf8.IsValid(PByte(Bytes), Length(Bytes));

  Assert.AreEqual(Expected, Actual);
end;

procedure TWsUtf8Tests.IsValid_LongAsciiWithTrailingInvalid_ReturnsFalse;
begin
  const AsciiRun = StringOfChar('a', AsciiRunLength);
  const AsciiBytes = TEncoding.ASCII.GetBytes(AsciiRun);
  const Bytes = AsciiBytes + [$FF];

  const Actual = TWsUtf8.IsValid(PByte(Bytes), Length(Bytes));

  Assert.IsFalse(Actual);
end;

procedure TWsUtf8Tests.Decode_MultiByteText_ReturnsString;
begin
  const Bytes = TEncoding.UTF8.GetBytes(SampleText);

  const Actual = TWsUtf8.Decode(PByte(Bytes), Length(Bytes));

  Assert.AreEqual(SampleText, Actual);
end;

procedure TWsUtf8Tests.Scan_Text_ReportsValidLength(const Hex: string; const ExpectedValidLen: Integer);
begin
  const Bytes = HexBytes(Hex);

  var ValidLen: NativeInt;
  TWsUtf8.Scan(PByte(Bytes), Length(Bytes), ValidLen);

  Assert.AreEqual<NativeInt>(ExpectedValidLen, ValidLen);
end;

procedure TWsUtf8Tests.Scan_Text_ReturnsOutcome(const Hex: string; const Expected: TWsUtf8Scan);
begin
  const Bytes = HexBytes(Hex);

  var ValidLen: NativeInt;
  const Actual = TWsUtf8.Scan(PByte(Bytes), Length(Bytes), ValidLen);

  Assert.AreEqual<TWsUtf8Scan>(Expected, Actual);
end;

end.
