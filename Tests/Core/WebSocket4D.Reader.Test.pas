unit WebSocket4D.Reader.Test;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  WebSocket4D.Types,
  WebSocket4D.Zstd.Types,
  WebSocket4D.SpscQueue,
  WebSocket4D.Reader;

type
  [TestFixture]
  TWsFrameReaderTests = class
  private const
    OpContinuation = 0;
    OpText         = 1;
    OpBinary       = 2;
    OpClose        = 8;
    OpPing         = 9;
    NoMessage      = '<none>';
    HelloPayload   = '{"op":10,"d":{"heartbeat_interval":41250}}';
    AckPayload     = '{"op":11,"d":null}';
    MaxMessageSize = 1024;

  private
    FQueue: TWsSpscQueue;
    FReader: TWsFrameReader;
    FControlOpcodes: TArray<TWsOpcode>;

    class function ServerFrame(const Opcode: Byte; const Payload: TBytes; const Fin: Boolean = True; const Rsv1: Boolean = False): TBytes; static;
    class function TextFrame(const Opcode: Byte; const Text: string; const Fin: Boolean = True): TBytes; static;
    class function ZlibStreamChunks(const Messages: array of string): TArray<TBytes>; static;
    procedure Configure(const Compression: TWsTransportCompression; const IsDeflate: Boolean; const MaxZstdWindowLog: Integer = TWsZstdWindowLog.DefaultLimit);
    procedure FeedByteByByte(const Bytes: TBytes);
    procedure FeedAll(const Bytes: TBytes);
    function NextMessageText: string;
    procedure RecordControl(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer);

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Feed_FragmentedWithPingByteByByte_PublishesJoinedMessage;

    [Test]
    procedure Feed_ManyFramesInOneChunk_PublishesInOrder;

    [Test]
    procedure Feed_MaskedServerFrame_RaisesProtocolError;

    [Test]
    procedure Feed_InvalidUtf8Text_RaisesProtocolError;

    [Test]
    procedure Feed_InvalidUtf8InMiddleFragment_RaisesBeforeLastFragment;

    [Test]
    procedure Feed_MessageAboveMaxSize_RaisesProtocolError;

    [Test]
    procedure Feed_WrappingContinuationLength_RaisesProtocolError;

    [Test]
    procedure Feed_FramesAfterClose_AreIgnored;

    [Test]
    procedure Feed_ZlibStreamSplitAcrossMessages_PublishesOnFlushMarker;

    [Test]
    procedure Feed_ZstdStreamMessages_PublishesEachMessage;

    [Test]
    procedure Feed_ZstdFrameWindowAboveLimit_RaisesTooBig;

    [Test]
    procedure Feed_PerMessageDeflate_InflatesPayload;
  end;

implementation

uses
  System.ZLib,
  WebSocket4D.Exceptions,
  WebSocket4D.Reader.Types,
  WebSocket4D.Deflater,
  WebSocket4D.Zstd.Loader,
  WebSocket4D.Defaults,
  WebSocket4D.Zstd.TestFactory;

const
  FragmentOne      = 'Hel';
  WrapGarbageLen   = 300;
  FailFastMessage  = 'Invalid UTF-8 must fail on the fragment that contains it, not at the end of the message';
  WrapMessage      = 'A length that would wrap the message size must fail with 1002, not overflow the buffer';
  FragmentTwo      = 'lo w';
  FragmentThree    = 'orld';
  JoinedFragments  = 'Hello world';
  PingBody         = 'p';
  FrameCount       = 50;
  FrameTextFormat  = '%s%d';
  DeflateText      = 'end';
  DeflateRepeat    = 300;
  RawWindowBits    = -15;
  DeflateLevel     = 6;
  ZlibSlack        = 128;
  AfterCloseText   = 'late';

procedure TWsFrameReaderTests.Setup;
begin
  FQueue  := TWsSpscQueue.Create(FrameCount * 2);
  FReader := TWsFrameReader.Create(FQueue);
  FReader.OnControl := RecordControl;
  FControlOpcodes := [];
  Configure(TWsTransportCompression.None, False);
end;

procedure TWsFrameReaderTests.TearDown;
begin
  FReader.Free;
  FQueue.Free;
end;

class function TWsFrameReaderTests.ServerFrame(const Opcode: Byte; const Payload: TBytes; const Fin: Boolean; const Rsv1: Boolean): TBytes;
begin
  var First := Opcode;
  if Fin then
  begin
    First := First or $80;
  end;
  if Rsv1 then
  begin
    First := First or $40;
  end;

  const Len = Length(Payload);
  const IsSmall = (Len < 126);
  if IsSmall then
  begin
    Result := [First, Byte(Len)];
  end
  else
  begin
    Result := [First, 126, Byte(Len shr 8), Byte(Len)];
  end;
  Result := Result + Payload;
end;

class function TWsFrameReaderTests.TextFrame(const Opcode: Byte; const Text: string; const Fin: Boolean): TBytes;
begin
  const Payload = TEncoding.UTF8.GetBytes(Text);
  Result := ServerFrame(Opcode, Payload, Fin);
end;

class function TWsFrameReaderTests.ZlibStreamChunks(const Messages: array of string): TArray<TBytes>;
begin
  var Stream: z_stream;
  FillChar(Stream, SizeOf(Stream), 0);
  deflateInit(Stream, Z_DEFAULT_COMPRESSION);
  try
    Result := [];
    for var Text in Messages do
    begin
      const Input = TEncoding.UTF8.GetBytes(Text);
      var Output: TBytes;
      SetLength(Output, Length(Input) + ZlibSlack);
      Stream.next_in   := PByte(Input);
      Stream.avail_in  := Length(Input);
      Stream.next_out  := PByte(Output);
      Stream.avail_out := Length(Output);
      deflate(Stream, Z_SYNC_FLUSH);
      SetLength(Output, Length(Output) - Integer(Stream.avail_out));
      Result := Result + [Output];
    end;
  finally
    deflateEnd(Stream);
  end;
end;

procedure TWsFrameReaderTests.Configure(const Compression: TWsTransportCompression; const IsDeflate: Boolean; const MaxZstdWindowLog: Integer);
begin
  var Options := Default(TWsReaderOptions);
  Options.MaxMessageSize       := MaxMessageSize;
  Options.ValidateUtf8         := True;
  Options.TransportCompression := Compression;
  Options.MaxZstdWindowLog     := MaxZstdWindowLog;
  Options.Deflate.IsEnabled    := IsDeflate;
  // The client loads libzstd before it configures the reader; do the same here.
  const IsZstd = (Compression = TWsTransportCompression.ZstdStream);
  if IsZstd then
  begin
    TWsZstdLoader.Ensure(TWsDefaults.Platform.Libraries);
  end;
  FReader.Configure(Options);
end;

procedure TWsFrameReaderTests.FeedByteByByte(const Bytes: TBytes);
begin
  for var Offset := 0 to High(Bytes) do
  begin
    FReader.Feed(@Bytes[Offset], 1);
  end;
end;

procedure TWsFrameReaderTests.FeedAll(const Bytes: TBytes);
begin
  FReader.Feed(PByte(Bytes), Length(Bytes));
end;

function TWsFrameReaderTests.NextMessageText: string;
begin
  var Msg: TWsMessage;
  const HasMessage = FQueue.TryPeek(Msg);
  if not HasMessage then
    Exit(NoMessage);

  Result := Msg.AsString;
  FQueue.Release;
end;

procedure TWsFrameReaderTests.RecordControl(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer);
begin
  FControlOpcodes := FControlOpcodes + [Opcode];
end;

procedure TWsFrameReaderTests.Feed_FragmentedWithPingByteByByte_PublishesJoinedMessage;
begin
  const Bytes = TextFrame(OpText, FragmentOne, False) +
                TextFrame(OpPing, PingBody) +
                TextFrame(OpContinuation, FragmentTwo, False) +
                TextFrame(OpContinuation, FragmentThree);

  FeedByteByByte(Bytes);

  Assert.AreEqual(JoinedFragments, NextMessageText);
  Assert.AreEqual(1, Integer(Length(FControlOpcodes)));
  Assert.AreEqual<TWsOpcode>(TWsOpcode.Ping, FControlOpcodes[0]);
end;

procedure TWsFrameReaderTests.Feed_ManyFramesInOneChunk_PublishesInOrder;
begin
  var Bytes: TBytes := [];
  for var Index := 0 to FrameCount - 1 do
  begin
    const Padding = StringOfChar('x', Index * 7);
    const Text = Format(FrameTextFormat, [Padding, Index]);
    Bytes := Bytes + TextFrame(OpText, Text);
  end;

  FeedAll(Bytes);

  for var Index := 0 to FrameCount - 1 do
  begin
    const Padding = StringOfChar('x', Index * 7);
    const Expected = Format(FrameTextFormat, [Padding, Index]);
    Assert.AreEqual(Expected, NextMessageText);
  end;
end;

procedure TWsFrameReaderTests.Feed_MaskedServerFrame_RaisesProtocolError;
begin
  const Bytes: TBytes = [$81, $81, 1, 2, 3, 4, Ord('a')];

  Assert.WillRaise(
    procedure
    begin
      FReader.Feed(PByte(Bytes), Length(Bytes));
    end,
    EWebSocketProtocolError);
end;

procedure TWsFrameReaderTests.Feed_InvalidUtf8Text_RaisesProtocolError;
begin
  const Bytes = ServerFrame(OpText, [$C0, $AF]);

  Assert.WillRaise(
    procedure
    begin
      FReader.Feed(PByte(Bytes), Length(Bytes));
    end,
    EWebSocketProtocolError);
end;

procedure TWsFrameReaderTests.Feed_InvalidUtf8InMiddleFragment_RaisesBeforeLastFragment;
begin
  const InvalidPayload: TBytes = [$C0, $AF];
  const FirstFrame = TextFrame(OpText, FragmentOne, False);
  const MiddleFrame = ServerFrame(OpContinuation, InvalidPayload, False);
  FeedAll(FirstFrame);

  Assert.WillRaise(
    procedure
    begin
      FeedAll(MiddleFrame);
    end,
    EWebSocketProtocolError,
    FailFastMessage);
end;

procedure TWsFrameReaderTests.Feed_MessageAboveMaxSize_RaisesProtocolError;
begin
  var Payload: TBytes;
  SetLength(Payload, MaxMessageSize + 1);
  const Bytes = ServerFrame(OpBinary, Payload);

  Assert.WillRaise(
    procedure
    begin
      FReader.Feed(PByte(Bytes), Length(Bytes));
    end,
    EWebSocketProtocolError);
end;

procedure TWsFrameReaderTests.Feed_WrappingContinuationLength_RaisesProtocolError;
begin
  const MaxLengthHeader: TBytes = [$80, $7F, $FF, $FF, $FF, $FF, $FF, $FF, $FF, $FF];
  var Garbage: TBytes;
  SetLength(Garbage, WrapGarbageLen);
  const Bytes = TextFrame(OpText, FragmentOne, False) + MaxLengthHeader + Garbage;

  var CloseCode: Word := 0;
  try
    FeedAll(Bytes);
  except
    on E: EWebSocketProtocolError do
    begin
      CloseCode := E.CloseCode;
    end;
  end;

  Assert.AreEqual<Word>(TWsCloseCode.ProtocolError, CloseCode, WrapMessage);
end;

procedure TWsFrameReaderTests.Feed_FramesAfterClose_AreIgnored;
begin
  const CloseBody: TBytes = [$03, $E8];
  const Bytes = ServerFrame(OpClose, CloseBody) + TextFrame(OpText, AfterCloseText);

  FeedAll(Bytes);

  Assert.AreEqual(NoMessage, NextMessageText);
  Assert.AreEqual<TWsOpcode>(TWsOpcode.Close, FControlOpcodes[0]);
end;

procedure TWsFrameReaderTests.Feed_ZlibStreamSplitAcrossMessages_PublishesOnFlushMarker;
begin
  Configure(TWsTransportCompression.ZlibStream, False);
  const Chunks = ZlibStreamChunks([HelloPayload, AckPayload]);
  const First = Chunks[0];
  const Half = Length(First) div 2;
  const FirstHalf = Copy(First, 0, Half);
  const SecondHalf = Copy(First, Half, MaxInt);

  const FirstFrame = ServerFrame(OpBinary, FirstHalf);
  const SecondFrame = ServerFrame(OpBinary, SecondHalf);
  const ThirdFrame = ServerFrame(OpBinary, Chunks[1]);

  FeedByteByByte(FirstFrame);
  const PendingAfterHalf = NextMessageText;
  FeedByteByByte(SecondFrame);
  FeedByteByByte(ThirdFrame);

  Assert.AreEqual(NoMessage, PendingAfterHalf);
  Assert.AreEqual(HelloPayload, NextMessageText);
  Assert.AreEqual(AckPayload, NextMessageText);
end;

procedure TWsFrameReaderTests.Feed_ZstdStreamMessages_PublishesEachMessage;
begin
  Configure(TWsTransportCompression.ZstdStream, False);
  const HelloChunk = TWsZstdTestFactory.HelloChunk;
  const AckChunk = TWsZstdTestFactory.AckChunk;
  const HelloFrame = ServerFrame(OpBinary, HelloChunk);
  const AckFrame = ServerFrame(OpBinary, AckChunk);

  FeedByteByByte(HelloFrame);
  FeedAll(AckFrame);

  Assert.AreEqual(TWsZstdTestFactory.HelloPayload, NextMessageText);
  Assert.AreEqual(TWsZstdTestFactory.AckPayload, NextMessageText);
end;

procedure TWsFrameReaderTests.Feed_ZstdFrameWindowAboveLimit_RaisesTooBig;
begin
  const BelowHelloWindow = TWsZstdTestFactory.HelloWindowLog - 1;
  Configure(TWsTransportCompression.ZstdStream, False, BelowHelloWindow);
  const HelloChunk = TWsZstdTestFactory.HelloChunk;
  const HelloFrame = ServerFrame(OpBinary, HelloChunk);

  var CloseCode: Word := 0;
  try
    FeedAll(HelloFrame);
  except
    on E: EWebSocketProtocolError do
      CloseCode := E.CloseCode;
  end;

  Assert.AreEqual(Word(TWsCloseCode.TooBig), CloseCode);
end;

procedure TWsFrameReaderTests.Feed_PerMessageDeflate_InflatesPayload;
begin
  Configure(TWsTransportCompression.None, True);
  const Deflater = TWsDeflater.Create(RawWindowBits, DeflateLevel);
  try
    const Repeated = StringOfChar('a', DeflateRepeat);
    const Text = Format('%s%s', [Repeated, DeflateText]);
    const Input = TEncoding.UTF8.GetBytes(Text);
    const Deflated = Deflater.Deflate(PByte(Input), Length(Input));
    var Payload: TBytes;
    SetLength(Payload, Deflated.Len);
    Move(Deflated.Payload^, Payload[0], Deflated.Len);

    const Frame = ServerFrame(OpText, Payload, True, True);

    FeedByteByByte(Frame);

    Assert.AreEqual(Text, NextMessageText);
  finally
    Deflater.Free;
  end;
end;

end.
