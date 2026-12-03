unit WebSocket4D.Reader;

interface

uses
  System.SysUtils,
  WebSocket4D.Types,
  WebSocket4D.FrameHeader,
  WebSocket4D.SpscQueue,
  WebSocket4D.SpscQueue.Types,
  WebSocket4D.Inflater,
  WebSocket4D.Zstd.Inflater,
  WebSocket4D.Reader.Types;

type
  /// Incremental RFC 6455 frame parser that runs on the reader thread. Payload
  /// bytes are streamed straight from the socket buffer into the queue slot
  /// (copied, or inflated), so a frame never has to be buffered whole.
  TWsFrameReader = class
  private const
    // RFC 7692 7.2.2 / Discord zlib-stream: Z_SYNC_FLUSH ends every message
    // with 00 00 FF FF (read little-endian as $FFFF0000).
    SyncFlushMarker: Cardinal = $FFFF0000;
    SyncFlushTail: array[0..3] of Byte = ($00, $00, $FF, $FF);
    SyncFlushLen = 4;
    SpinsBeforeSleep = 64;
    ZlibWindowBits = 15;
    RawWindowBits = -15;

  private
    FQueue: TWsSpscQueue;
    FOptions: TWsReaderOptions;
    FZlibInflater: TWsInflater;
    FZstdInflater: TWsZstdInflater;
    FRawInflater: TWsInflater;
    FOnControl: TWsControlFrameEvent;
    FOnMessage: TWsMessageProc;
    FIsCancelled: Boolean;
    FIsCloseReceived: Boolean;

    FHeaderBytes: array[0..TWsFrameHeader.MaxHeaderLen - 1] of Byte;
    FHeaderFill: Integer;
    FIsInFrame: Boolean;
    FIsFin: Boolean;
    FIsControl: Boolean;
    FControlOpcode: TWsOpcode;
    FFrameRemaining: UInt64;
    FControlPayload: array[0..TWsLimits.MaxControlPayload - 1] of Byte;
    FControlLen: Integer;

    FSlot: PWsSlot;
    FIsTextChecked: Boolean;
    FValidatedLen: Integer;
    FIsInMessage: Boolean;
    FIsCompressed: Boolean;
    FZlibTail: Cardinal;

    procedure GuardQueue(const Queue: TWsSpscQueue);
    procedure FreeInflaters;
    procedure CreateStreamInflater(const Compression: TWsTransportCompression);
    function ReadHeader(const Source: PByte; const Avail: Integer): Integer;
    procedure BeginFrame(const Header: TWsFrameHeader);
    procedure ValidateHeader(const Header: TWsFrameHeader);
    procedure BeginDataFrame(const Header: TWsFrameHeader);
    procedure StartMessage(const Opcode: TWsOpcode; const IsCompressed: Boolean);
    function AcquireSlot: PWsSlot;
    procedure AppendPayload(const Source: PByte; const Count: Integer);
    procedure AppendData(const Source: PByte; const Count: Integer);
    procedure ValidateNewText;
    procedure TrackZlibTail(const Source: PByte; const Count: Integer);
    procedure EndFrame;
    procedure EndControlFrame;
    procedure EndMessage;
    procedure CompleteMessage;

  public
    constructor Create(const Queue: TWsSpscQueue);
    destructor Destroy; override;

    procedure Configure(const Options: TWsReaderOptions);
    procedure Feed(const Source: PByte; const Count: Integer);
    procedure Cancel;

    property OnControl: TWsControlFrameEvent read FOnControl write FOnControl;
    property OnMessage: TWsMessageProc read FOnMessage write FOnMessage;
  end;

implementation

uses
  System.Math,
  System.Classes,
  WebSocket4D.Exceptions,
  WebSocket4D.Utf8;

const
  MaskedFrameMessage            = 'Server frames must not be masked';
  ReservedBitsMessage           = 'Reserved bits set without a negotiated extension';
  ReservedOpcodeMessage         = 'Reserved opcode %d';
  BadControlFrameMessage        = 'Control frame fragmented or longer than %d bytes';
  UnexpectedContinueMessage     = 'Continuation frame without a message in progress';
  UnexpectedStartMessage        = 'New data frame while a fragmented message is in progress';
  TooBigMessage                 = 'Message exceeds %d bytes';
  InvalidLengthMessage          = 'Payload length has its most significant bit set';
  InvalidUtf8Message            = 'Text message is not valid UTF-8';
  CancelledMessage              = 'Reader cancelled';
  MissingQueueMessage           = 'Frame reader needs a queue';
  UnsupportedCompressionMessage = 'Unsupported transport compression %d';

{ TWsFrameReader }

constructor TWsFrameReader.Create(const Queue: TWsSpscQueue);
begin
  inherited Create;
  GuardQueue(Queue);
  FQueue := Queue;
end;

destructor TWsFrameReader.Destroy;
begin
  FreeInflaters;
  inherited;
end;

procedure TWsFrameReader.GuardQueue(const Queue: TWsSpscQueue);
begin
  if not Assigned(Queue) then
    raise EArgumentNilException.Create(MissingQueueMessage);
end;

procedure TWsFrameReader.Configure(const Options: TWsReaderOptions);
begin
  FreeInflaters;
  FOptions := Options;
  CreateStreamInflater(Options.TransportCompression);
  if Options.Deflate.IsEnabled then
  begin
    FRawInflater := TWsInflater.Create(RawWindowBits);
  end;

  FIsCancelled     := False;
  FIsCloseReceived := False;
  FHeaderFill      := 0;
  FIsInFrame       := False;
  FIsInMessage     := False;
  FIsCompressed    := False;
  FSlot            := nil;
  FIsTextChecked   := False;
  FValidatedLen    := 0;
  FZlibTail        := 0;
end;

procedure TWsFrameReader.FreeInflaters;
begin
  FreeAndNil(FZlibInflater);
  FreeAndNil(FZstdInflater);
  FreeAndNil(FRawInflater);
end;

procedure TWsFrameReader.CreateStreamInflater(const Compression: TWsTransportCompression);
begin
  case Compression of
    TWsTransportCompression.None       : Exit;
    TWsTransportCompression.ZlibStream : FZlibInflater := TWsInflater.Create(ZlibWindowBits);
    TWsTransportCompression.ZstdStream : FZstdInflater := TWsZstdInflater.Create(FOptions.MaxZstdWindowLog);
  else
    raise ENotSupportedException.CreateFmt(UnsupportedCompressionMessage, [Ord(Compression)]);
  end;
end;

procedure TWsFrameReader.Feed(const Source: PByte; const Count: Integer);
begin
  var Position := Source;
  var Remaining := Count;
  // RFC 6455 5.5.1: nothing after a Close frame is processed.
  while (Remaining > 0) and not FIsCloseReceived do
  begin
    if not FIsInFrame then
    begin
      const Used = ReadHeader(Position, Remaining);
      Inc(Position, Used);
      Dec(Remaining, Used);
      Continue;
    end;

    const Available = UInt64(Remaining);
    const Take = Integer(Min(Available, FFrameRemaining));
    AppendPayload(Position, Take);
    Inc(Position, Take);
    Dec(Remaining, Take);
    Dec(FFrameRemaining, Take);
    const IsFrameComplete = (FFrameRemaining = 0);
    if IsFrameComplete then
    begin
      EndFrame;
    end;
  end;
end;

function TWsFrameReader.ReadHeader(const Source: PByte; const Avail: Integer): Integer;
begin
  var Header: TWsFrameHeader;
  const IsHeaderEmpty = (FHeaderFill = 0);
  const IsDecodedInPlace = (IsHeaderEmpty and TWsFrameHeader.TryDecode(Source, Avail, Header));
  if IsDecodedInPlace then
  begin
    BeginFrame(Header);
    Exit(Header.HeaderLen);
  end;

  const Previous = FHeaderFill;
  const Take = Min(Avail, TWsFrameHeader.MaxHeaderLen - Previous);
  Move(Source^, FHeaderBytes[Previous], Take);
  const IsDecoded = TWsFrameHeader.TryDecode(@FHeaderBytes[0], Previous + Take, Header);
  if IsDecoded then
  begin
    FHeaderFill := 0;
    BeginFrame(Header);
    Exit(Header.HeaderLen - Previous);
  end;

  FHeaderFill := Previous + Take;
  Result := Take;
end;

procedure TWsFrameReader.BeginFrame(const Header: TWsFrameHeader);
begin
  ValidateHeader(Header);
  FIsFin          := Header.Fin;
  FFrameRemaining := Header.PayloadLen;
  FIsControl      := Header.Opcode >= Ord(TWsOpcode.Close);
  if FIsControl then
  begin
    FControlOpcode := TWsOpcode(Header.Opcode);
    FControlLen    := 0;
  end
  else
  begin
    BeginDataFrame(Header);
  end;

  FIsInFrame := FFrameRemaining > 0;
  if not FIsInFrame then
  begin
    EndFrame;
  end;
end;

procedure TWsFrameReader.ValidateHeader(const Header: TWsFrameHeader);
begin
  if not Header.IsLengthValid then
    raise EWebSocketProtocolError.Create(TWsCloseCode.ProtocolError, InvalidLengthMessage);

  if Header.Masked then
    raise EWebSocketProtocolError.Create(TWsCloseCode.ProtocolError, MaskedFrameMessage);

  const IsDataOpcode = (Header.Opcode <= Ord(TWsOpcode.Binary));
  const IsControl = (Header.Opcode >= Ord(TWsOpcode.Close));
  const IsControlOpcode = (IsControl and (Header.Opcode <= Ord(TWsOpcode.Pong)));
  if not (IsDataOpcode or IsControlOpcode) then
    raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.ProtocolError, ReservedOpcodeMessage, [Header.Opcode]);

  // RFC 7692 6.1: RSV1 marks a compressed message and is only valid on its first frame.
  const IsFirstDataFrame = ((Header.Opcode = Ord(TWsOpcode.Text)) or (Header.Opcode = Ord(TWsOpcode.Binary)));
  const IsRsv1Allowed = (FOptions.Deflate.IsEnabled and IsFirstDataFrame);
  const HasBadReservedBits = (Header.Rsv23 or (Header.Rsv1 and not IsRsv1Allowed));
  if HasBadReservedBits then
    raise EWebSocketProtocolError.Create(TWsCloseCode.ProtocolError, ReservedBitsMessage);

  const IsTooLongControl = (Header.PayloadLen > TWsLimits.MaxControlPayload);
  const IsBadControl = (IsControl and (not Header.Fin or IsTooLongControl));
  if IsBadControl then
    raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.ProtocolError, BadControlFrameMessage, [TWsLimits.MaxControlPayload]);
end;

procedure TWsFrameReader.BeginDataFrame(const Header: TWsFrameHeader);
begin
  const IsContinuation = (Header.Opcode = Ord(TWsOpcode.Continuation));
  const IsOrphanContinuation = (IsContinuation and not FIsInMessage);
  const IsInterleavedStart = (not IsContinuation and FIsInMessage);
  if IsOrphanContinuation then
    raise EWebSocketProtocolError.Create(TWsCloseCode.ProtocolError, UnexpectedContinueMessage);
  if IsInterleavedStart then
    raise EWebSocketProtocolError.Create(TWsCloseCode.ProtocolError, UnexpectedStartMessage);

  if not IsContinuation then
  begin
    StartMessage(TWsOpcode(Header.Opcode), Header.Rsv1);
  end;

  const IsPlain = (not FIsCompressed and (FOptions.TransportCompression = TWsTransportCompression.None));
  if IsPlain then
  begin
    // Compared against the room left, not Len + PayloadLen: that sum can wrap around.
    const Room = UInt64(FOptions.MaxMessageSize - FSlot.Len);
    const IsTooBig = (Header.PayloadLen > Room);
    if IsTooBig then
      raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.TooBig, TooBigMessage, [FOptions.MaxMessageSize]);
    const Total = FSlot.Len + Integer(Header.PayloadLen);
    FSlot.EnsureCapacity(Total);
  end;
end;

procedure TWsFrameReader.StartMessage(const Opcode: TWsOpcode; const IsCompressed: Boolean);
begin
  FIsInMessage  := True;
  FIsCompressed := IsCompressed;

  // Discord zlib-stream: one inflated message may span several WebSocket
  // messages, so an unfinished slot stays open until the flush marker arrives.
  if Assigned(FSlot) then
    Exit;

  FSlot := AcquireSlot;
  FSlot.Opcode   := Opcode;
  FValidatedLen  := 0;
  FIsTextChecked := (FOptions.ValidateUtf8 and (Opcode = TWsOpcode.Text));
end;

function TWsFrameReader.AcquireSlot: PWsSlot;
begin
  var Spins := 0;
  while not FQueue.TryAcquire(Result) do
  begin
    if FIsCancelled then
      raise EWebSocketCancelled.Create(CancelledMessage);

    FQueue.WakeConsumer;
    Inc(Spins);
    const ShouldSpin = (Spins < SpinsBeforeSleep);
    if ShouldSpin then
    begin
      TThread.Yield;
    end
    else
    begin
      TThread.Sleep(1);
    end;
  end;
end;

procedure TWsFrameReader.AppendPayload(const Source: PByte; const Count: Integer);
begin
  if FIsControl then
  begin
    Move(Source^, FControlPayload[FControlLen], Count);
    Inc(FControlLen, Count);
  end
  else
  begin
    AppendData(Source, Count);
    if FIsTextChecked then
    begin
      // A message that ends with this chunk is validated once, right away, in CompleteMessage.
      const IsMessageEnd = (FIsFin and (UInt64(Count) = FFrameRemaining));
      if not IsMessageEnd then
      begin
        ValidateNewText;
      end;
    end;
  end;
end;

procedure TWsFrameReader.AppendData(const Source: PByte; const Count: Integer);
begin
  if FIsCompressed then
  begin
    FRawInflater.Inflate(Source, Count, FSlot.Buffer, FSlot.Len, FOptions.MaxMessageSize);
    Exit;
  end;

  case FOptions.TransportCompression of
    TWsTransportCompression.None:
      begin
        Move(Source^, FSlot.Buffer[FSlot.Len], Count);
        Inc(FSlot.Len, Count);
      end;
    TWsTransportCompression.ZlibStream:
      begin
        TrackZlibTail(Source, Count);
        FZlibInflater.Inflate(Source, Count, FSlot.Buffer, FSlot.Len, FOptions.MaxMessageSize);
      end;
    TWsTransportCompression.ZstdStream:
      begin
        FZstdInflater.Inflate(Source, Count, FSlot.Buffer, FSlot.Len, FOptions.MaxMessageSize);
      end;
  else
    raise ENotSupportedException.CreateFmt(UnsupportedCompressionMessage, [Ord(FOptions.TransportCompression)]);
  end;
end;

procedure TWsFrameReader.ValidateNewText;
begin
  // RFC 6455 8.1, failing fast: only the bytes added since the last check are scanned,
  // so each byte is still validated once. A character split across frames stays pending.
  var ValidLen: NativeInt;
  const Pending = FSlot.Len - FValidatedLen;
  const Outcome = TWsUtf8.Scan(PByte(FSlot.Buffer) + FValidatedLen, Pending, ValidLen);
  const IsInvalid = (Outcome = TWsUtf8Scan.Invalid);
  if IsInvalid then
    raise EWebSocketProtocolError.Create(TWsCloseCode.InvalidPayload, InvalidUtf8Message);
  Inc(FValidatedLen, ValidLen);
end;

procedure TWsFrameReader.TrackZlibTail(const Source: PByte; const Count: Integer);
begin
  const HasFullTail = (Count >= SyncFlushLen);
  if HasFullTail then
  begin
    FZlibTail := PCardinal(Source + Count - SyncFlushLen)^;
    Exit;
  end;

  for var Offset := 0 to Count - 1 do
  begin
    FZlibTail := (FZlibTail shr 8) or (Cardinal(Source[Offset]) shl 24);
  end;
end;

procedure TWsFrameReader.EndFrame;
begin
  FIsInFrame := False;
  if FIsControl then
  begin
    EndControlFrame;
  end
  else if FIsFin then
  begin
    EndMessage;
  end;
end;

procedure TWsFrameReader.EndControlFrame;
begin
  FIsCloseReceived := (FControlOpcode = TWsOpcode.Close);
  if Assigned(FOnControl) then
  begin
    FOnControl(FControlOpcode, @FControlPayload[0], FControlLen);
  end;
end;

procedure TWsFrameReader.EndMessage;
begin
  FIsInMessage := False;
  // Discord zstd-stream flushes once per WebSocket message, so only zlib-stream waits for a marker.
  const IsZlibStream = (FOptions.TransportCompression = TWsTransportCompression.ZlibStream);
  const IsAwaitingFlush = (IsZlibStream and (FZlibTail <> SyncFlushMarker));
  if FIsCompressed then
  begin
    FRawInflater.Inflate(@SyncFlushTail[0], SyncFlushLen, FSlot.Buffer, FSlot.Len, FOptions.MaxMessageSize);
    if FOptions.Deflate.ServerNoContextTakeover then
    begin
      FRawInflater.Reset;
    end;
  end
  else if IsAwaitingFlush then
  begin
    Exit;
  end;

  CompleteMessage;
end;

procedure TWsFrameReader.CompleteMessage;
begin
  var Msg: TWsMessage;
  Msg.Opcode  := FSlot.Opcode;
  Msg.Payload := PByte(FSlot.Buffer);
  Msg.Len     := FSlot.Len;

  if FIsTextChecked then
  begin
    const Pending = FSlot.Len - FValidatedLen;
    const IsValidText = TWsUtf8.IsValid(Msg.Payload + FValidatedLen, Pending);
    if not IsValidText then
      raise EWebSocketProtocolError.Create(TWsCloseCode.InvalidPayload, InvalidUtf8Message);
  end;

  if Assigned(FOnMessage) then
  begin
    FOnMessage(Msg);
  end;

  FSlot := nil;
  FQueue.Publish;
end;

procedure TWsFrameReader.Cancel;
begin
  FIsCancelled := True;
end;

end.
