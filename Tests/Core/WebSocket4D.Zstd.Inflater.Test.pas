unit WebSocket4D.Zstd.Inflater.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Zstd.Inflater;

type
  /// Needs libzstd.dll next to the test executable.
  [TestFixture]
  TWsZstdInflaterTests = class
  private
    FInflater: TWsZstdInflater;

    function InflateText(const Chunk: TBytes): string;
    function InflateByteByByte(const Chunk: TBytes): string;
    function InflateExpectingError(const Chunk: TBytes; const MaxLen: Integer): Word;

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Inflate_TwoFlushedMessages_RestoresBothWithSharedContext;

    [Test]
    procedure Inflate_ByteByByte_RestoresMessage;

    [Test]
    procedure Reset_AfterMessage_DecodesNewFrame;

    [Test]
    procedure Inflate_CorruptInput_RaisesInvalidPayload;

    [Test]
    procedure Inflate_AboveMaxLen_RaisesTooBig;

    [Test]
    procedure Inflate_FrameWindowAtLimit_RestoresMessage;

    [Test]
    procedure Inflate_FrameWindowAboveLimit_RaisesTooBig;

    [Test]
    procedure Reset_AfterRejectedWindow_KeepsLimit;
  end;

implementation

uses
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.Zstd.Types,
  WebSocket4D.Zstd.Loader,
  WebSocket4D.Defaults,
  WebSocket4D.Zstd.TestFactory;

const
  SmallLimit = 10;
  NoError    = 0;

{ TWsZstdInflaterTests }

procedure TWsZstdInflaterTests.Setup;
begin
  TWsZstdLoader.Ensure(TWsDefaults.Platform.Libraries);
  FInflater := TWsZstdInflater.Create(TWsZstdWindowLog.DefaultLimit);
end;

procedure TWsZstdInflaterTests.TearDown;
begin
  FInflater.Free;
end;

function TWsZstdInflaterTests.InflateText(const Chunk: TBytes): string;
begin
  var Output: TBytes;
  var OutLen := 0;
  FInflater.Inflate(PByte(Chunk), Length(Chunk), Output, OutLen, MaxInt);
  Result := TEncoding.UTF8.GetString(Output, 0, OutLen);
end;

function TWsZstdInflaterTests.InflateByteByByte(const Chunk: TBytes): string;
begin
  var Output: TBytes;
  var OutLen := 0;
  for var Offset := 0 to High(Chunk) do
  begin
    FInflater.Inflate(@Chunk[Offset], 1, Output, OutLen, MaxInt);
  end;
  Result := TEncoding.UTF8.GetString(Output, 0, OutLen);
end;

function TWsZstdInflaterTests.InflateExpectingError(const Chunk: TBytes; const MaxLen: Integer): Word;
begin
  Result := NoError;
  var Output: TBytes;
  var OutLen := 0;
  try
    FInflater.Inflate(PByte(Chunk), Length(Chunk), Output, OutLen, MaxLen);
  except
    on E: EWebSocketProtocolError do
      Result := E.CloseCode;
  end;
end;

procedure TWsZstdInflaterTests.Inflate_TwoFlushedMessages_RestoresBothWithSharedContext;
begin
  const HelloChunk = TWsZstdTestFactory.HelloChunk;
  const AckChunk = TWsZstdTestFactory.AckChunk;

  const Hello = InflateText(HelloChunk);
  const Ack = InflateText(AckChunk);

  Assert.AreEqual(TWsZstdTestFactory.HelloPayload, Hello);
  Assert.AreEqual(TWsZstdTestFactory.AckPayload, Ack);
end;

procedure TWsZstdInflaterTests.Inflate_ByteByByte_RestoresMessage;
begin
  const HelloChunk = TWsZstdTestFactory.HelloChunk;

  const Hello = InflateByteByByte(HelloChunk);

  Assert.AreEqual(TWsZstdTestFactory.HelloPayload, Hello);
end;

procedure TWsZstdInflaterTests.Reset_AfterMessage_DecodesNewFrame;
begin
  const HelloChunk = TWsZstdTestFactory.HelloChunk;
  InflateText(HelloChunk);

  FInflater.Reset;
  const Hello = InflateText(HelloChunk);

  Assert.AreEqual(TWsZstdTestFactory.HelloPayload, Hello);
end;

procedure TWsZstdInflaterTests.Inflate_CorruptInput_RaisesInvalidPayload;
begin
  const Corrupt: TBytes = [$FF, $FF, $FF, $FF, $FF, $FF];

  const CloseCode = InflateExpectingError(Corrupt, MaxInt);

  Assert.AreEqual(Word(TWsCloseCode.InvalidPayload), CloseCode);
end;

procedure TWsZstdInflaterTests.Inflate_AboveMaxLen_RaisesTooBig;
begin
  const HelloChunk = TWsZstdTestFactory.HelloChunk;

  const CloseCode = InflateExpectingError(HelloChunk, SmallLimit);

  Assert.AreEqual(Word(TWsCloseCode.TooBig), CloseCode);
end;

procedure TWsZstdInflaterTests.Inflate_FrameWindowAtLimit_RestoresMessage;
begin
  const Chunk = TWsZstdTestFactory.HelloChunkWithWindowLog(TWsZstdWindowLog.DefaultLimit);

  const Hello = InflateText(Chunk);

  Assert.AreEqual(TWsZstdTestFactory.HelloPayload, Hello);
end;

procedure TWsZstdInflaterTests.Inflate_FrameWindowAboveLimit_RaisesTooBig;
begin
  const Chunk = TWsZstdTestFactory.HelloChunkWithWindowLog(TWsZstdWindowLog.DefaultLimit + 1);

  const CloseCode = InflateExpectingError(Chunk, MaxInt);

  Assert.AreEqual(Word(TWsCloseCode.TooBig), CloseCode);
end;

procedure TWsZstdInflaterTests.Reset_AfterRejectedWindow_KeepsLimit;
begin
  const Chunk = TWsZstdTestFactory.HelloChunkWithWindowLog(TWsZstdWindowLog.DefaultLimit + 1);
  InflateExpectingError(Chunk, MaxInt);

  FInflater.Reset;
  const CloseCode = InflateExpectingError(Chunk, MaxInt);

  Assert.AreEqual(Word(TWsCloseCode.TooBig), CloseCode);
end;

end.
