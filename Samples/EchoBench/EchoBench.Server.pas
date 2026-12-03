unit EchoBench.Server;

interface

uses
  System.SysUtils,
  System.Classes,
  IdContext,
  IdIOHandler,
  IdTCPServer,
  WebSocket4D.Inflater,
  WebSocket4D.Deflater,
  EchoBench.Server.Types;

type
  TBenchServer = class
  private const
    BatchSize       = 1024 * 1024;
    SequenceLen     = 4;
    MaxSmallLen     = 125;
    MaxMediumLen    = $FFFF;
    RawWindowBits   = -15;
    DeflateLevel    = 1;
    BitsPerSeqByte  = 7;

  private
    FServer: TIdTCPServer;

    class function EncodeHeader(const Opcode: Byte; const Len: Int64; const Fin: Boolean; const Rsv1: Boolean): TBytes; static;
    class function InflateMessage(const Inflater: TWsInflater; const Payload: TBytes): TBytes; static;
    class function ParseBenchRequest(const Command: string): TBenchRequest; static;
    class procedure WriteSequence(const Target: PByte; const Seq: Integer; const IsText: Boolean); static;
    procedure HandleExecute(AContext: TIdContext);
    procedure ServeConnection(const Context: TIdContext);
    function AcceptHandshake(const IO: TIdIOHandler): Boolean;
    function ReadFrame(const IO: TIdIOHandler): TBenchFrame;
    procedure HandleCommand(const IO: TIdIOHandler; const Frame: TBenchFrame; const Deflater: TWsDeflater);
    procedure HandleTextCommand(const IO: TIdIOHandler; const Frame: TBenchFrame; const Deflater: TWsDeflater);
    procedure SendFragmented(const IO: TIdIOHandler; const Text: string);
    procedure StreamBench(const IO: TIdIOHandler; const Request: TBenchRequest);
    procedure StreamCompressed(const IO: TIdIOHandler; const Request: TBenchRequest; const Deflater: TWsDeflater);
    procedure WriteFrame(const IO: TIdIOHandler; const Opcode: Byte; const Payload: TBytes; const Fin: Boolean = True; const Rsv1: Boolean = False);

  public
    constructor Create(const Port: Word);
    destructor Destroy; override;
  end;

implementation

uses
  System.Math,
  IdGlobal,
  IdException,
  WebSocket4D.Client.Handshake;

const
  OpContinuation       = 0;
  OpText               = 1;
  OpBinary             = 2;
  OpClose              = 8;
  OpPing               = 9;
  OpPong               = 10;
  CommandBench         = 'bench ';
  CommandFragment      = 'frag:';
  CommandPing          = 'ping';
  CommandClose         = 'close';
  TextKind             = 't';
  PingPayload          = 'hello';
  MidPingPayload       = 'mid';
  PongReplyFormat      = 'pong-received:%s';
  CloseReason          = 'bye';
  HeaderKeyPrefix      = 'Sec-WebSocket-Key:';
  HeaderExtPrefix      = 'Sec-WebSocket-Extensions:';
  PerMessageDeflate    = 'permessage-deflate';
  ServerErrorFormat    = '  server error: %s: %s';
  ResponseStatus       = 'HTTP/1.1 101 Switching Protocols';
  ResponseUpgrade      = 'Upgrade: websocket';
  ResponseConnection   = 'Connection: Upgrade';
  ResponseAcceptFormat = 'Sec-WebSocket-Accept: %s';
  ResponseDeflate      = 'Sec-WebSocket-Extensions: permessage-deflate; client_no_context_takeover';
  CrLf                 = #13#10;
  CommandSeparator     = ' ';
  NormalClosure        = 1000;

{ TBenchServer }

class function TBenchServer.EncodeHeader(const Opcode: Byte; const Len: Int64; const Fin: Boolean; const Rsv1: Boolean): TBytes;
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

  const IsSmall = (Len <= MaxSmallLen);
  const IsMedium = (Len <= MaxMediumLen);
  if IsSmall then
  begin
    Result := [First, Byte(Len)];
  end
  else if IsMedium then
  begin
    Result := [First, 126, Byte(Len shr 8), Byte(Len)];
  end
  else
  begin
    SetLength(Result, 10);
    Result[0] := First;
    Result[1] := 127;
    for var ByteIndex := 0 to 7 do
    begin
      Result[2 + ByteIndex] := Byte(Len shr ((7 - ByteIndex) * 8));
    end;
  end;
end;

class function TBenchServer.InflateMessage(const Inflater: TWsInflater; const Payload: TBytes): TBytes;
begin
  const Input = Payload + [$00, $00, $FF, $FF];
  var Output: TBytes;
  var OutLen := 0;
  Inflater.Inflate(PByte(Input), Length(Input), Output, OutLen, MaxInt);
  Inflater.Reset;
  Result := Copy(Output, 0, OutLen);
end;

class function TBenchServer.ParseBenchRequest(const Command: string): TBenchRequest;
begin
  const Parts = Command.Split([CommandSeparator]);
  const RequestedSize = StrToInt(Parts[2]);
  Result.Count  := StrToInt(Parts[1]);
  Result.Size   := Max(RequestedSize, SequenceLen);
  Result.IsText := ((Length(Parts) > 3) and (Parts[3] = TextKind));
end;

class procedure TBenchServer.WriteSequence(const Target: PByte; const Seq: Integer; const IsText: Boolean);
begin
  if not IsText then
  begin
    PInteger(Target)^ := Seq;
    Exit;
  end;

  for var ByteIndex := 0 to SequenceLen - 1 do
  begin
    Target[ByteIndex] := (Seq shr (BitsPerSeqByte * ByteIndex)) and $7F;
  end;
end;

constructor TBenchServer.Create(const Port: Word);
begin
  inherited Create;
  FServer := TIdTCPServer.Create(nil);
  FServer.DefaultPort := Port;
  FServer.OnExecute   := HandleExecute;
  FServer.Active      := True;
end;

destructor TBenchServer.Destroy;
begin
  FServer.Active := False;
  FServer.Free;
  inherited;
end;

procedure TBenchServer.HandleExecute(AContext: TIdContext);
begin
  try
    ServeConnection(AContext);
  except
    on E: EIdConnClosedGracefully do
      raise;
    on E: Exception do
    begin
      const ErrorLine = Format(ServerErrorFormat, [E.ClassName, E.Message]);
      Writeln(ErrorLine);
      raise;
    end;
  end;
end;

procedure TBenchServer.ServeConnection(const Context: TIdContext);
begin
  const Connection = Context.Connection;
  const IO = Connection.IOHandler;
  const UseDeflate = AcceptHandshake(IO);
  var Deflater: TWsDeflater := nil;
  var Inflater: TWsInflater := nil;
  if UseDeflate then
  begin
    Deflater := TWsDeflater.Create(RawWindowBits, DeflateLevel);
    Inflater := TWsInflater.Create(RawWindowBits);
  end;

  try
    while Connection.Connected do
    begin
      var Frame := ReadFrame(IO);
      if Frame.IsCompressed then
      begin
        Frame.Payload := InflateMessage(Inflater, Frame.Payload);
      end;

      const IsClose = (Frame.Opcode = OpClose);
      if IsClose then
      begin
        WriteFrame(IO, OpClose, Frame.Payload);
        Connection.Disconnect;
        Exit;
      end;
      HandleCommand(IO, Frame, Deflater);
    end;
  finally
    Deflater.Free;
    Inflater.Free;
  end;
end;

function TBenchServer.AcceptHandshake(const IO: TIdIOHandler): Boolean;
begin
  var Key := '';
  Result := False;
  var Line := IO.ReadLn;
  while not Line.IsEmpty do
  begin
    const IsKeyHeader = Line.StartsWith(HeaderKeyPrefix, True);
    const IsExtensionHeader = Line.StartsWith(HeaderExtPrefix, True);
    if IsKeyHeader then
    begin
      const RawKey = Line.Substring(HeaderKeyPrefix.Length);
      Key := RawKey.Trim;
    end
    else if IsExtensionHeader then
    begin
      Result := Line.Contains(PerMessageDeflate);
    end;
    Line := IO.ReadLn;
  end;

  const AcceptKey = TWsHandshake.AcceptFor(Key);
  const AcceptLine = Format(ResponseAcceptFormat, [AcceptKey]);
  const Lines = TStringList.Create;
  try
    Lines.LineBreak := CrLf;
    Lines.Add(ResponseStatus);
    Lines.Add(ResponseUpgrade);
    Lines.Add(ResponseConnection);
    Lines.Add(AcceptLine);
    if Result then
    begin
      Lines.Add(ResponseDeflate);
    end;
    Lines.Add('');
    IO.Write(Lines.Text, IndyTextEncoding_ASCII);
  finally
    Lines.Free;
  end;
end;

function TBenchServer.ReadFrame(const IO: TIdIOHandler): TBenchFrame;
begin
  var Head: TIdBytes;
  IO.ReadBytes(Head, 2, False);
  Result.Opcode       := Head[0] and $0F;
  Result.IsCompressed := (Head[0] and $40) <> 0;

  var Len: Int64 := Head[1] and $7F;
  const IsMedium = (Len = 126);
  const IsLarge = (Len = 127);
  if IsMedium then
  begin
    IO.ReadBytes(Head, 2, False);
    Len := (Head[0] shl 8) or Head[1];
  end
  else if IsLarge then
  begin
    IO.ReadBytes(Head, 8, False);
    Len := 0;
    for var LenByte in Head do
    begin
      Len := (Len shl 8) or LenByte;
    end;
  end;

  var MaskKey: TIdBytes;
  IO.ReadBytes(MaskKey, 4, False);
  var Payload: TIdBytes;
  IO.ReadBytes(Payload, Len, False);
  for var Offset := 0 to High(Payload) do
  begin
    Payload[Offset] := Payload[Offset] xor MaskKey[Offset and 3];
  end;
  Result.Payload := TBytes(Payload);
end;

procedure TBenchServer.HandleCommand(const IO: TIdIOHandler; const Frame: TBenchFrame; const Deflater: TWsDeflater);
begin
  case Frame.Opcode of
    OpPing : WriteFrame(IO, OpPong, Frame.Payload);
    OpPong :
      begin
        const PongText = TEncoding.UTF8.GetString(Frame.Payload);
        const Reply = Format(PongReplyFormat, [PongText]);
        const ReplyBytes = TEncoding.UTF8.GetBytes(Reply);
        WriteFrame(IO, OpText, ReplyBytes);
      end;
    OpText : HandleTextCommand(IO, Frame, Deflater);
  else
    WriteFrame(IO, Frame.Opcode, Frame.Payload);
  end;
end;

procedure TBenchServer.HandleTextCommand(const IO: TIdIOHandler; const Frame: TBenchFrame; const Deflater: TWsDeflater);
begin
  const Text = TEncoding.UTF8.GetString(Frame.Payload);
  const IsBench = Text.StartsWith(CommandBench);
  const IsFragment = Text.StartsWith(CommandFragment);
  const IsPing = (Text = CommandPing);
  const IsClose = (Text = CommandClose);
  if IsBench then
  begin
    const Request = ParseBenchRequest(Text);
    if Assigned(Deflater) then
    begin
      StreamCompressed(IO, Request, Deflater);
    end
    else
    begin
      StreamBench(IO, Request);
    end;
  end
  else if IsFragment then
  begin
    const FragmentText = Text.Substring(CommandFragment.Length);
    SendFragmented(IO, FragmentText);
  end
  else if IsPing then
  begin
    const PingBytes = TEncoding.UTF8.GetBytes(PingPayload);
    WriteFrame(IO, OpPing, PingBytes);
  end
  else if IsClose then
  begin
    const ReasonBytes = TEncoding.UTF8.GetBytes(CloseReason);
    const CloseBody = [Byte(NormalClosure shr 8), Byte(NormalClosure)] + ReasonBytes;
    WriteFrame(IO, OpClose, CloseBody);
  end
  else
  begin
    WriteFrame(IO, OpText, Frame.Payload);
  end;
end;

procedure TBenchServer.SendFragmented(const IO: TIdIOHandler; const Text: string);
begin
  const Bytes = TEncoding.UTF8.GetBytes(Text);
  const Third = Length(Bytes) div 3;
  const FirstPart = Copy(Bytes, 0, Third);
  const MiddlePart = Copy(Bytes, Third, Third);
  const LastPart = Copy(Bytes, 2 * Third, MaxInt);
  const MidPingBytes = TEncoding.UTF8.GetBytes(MidPingPayload);
  WriteFrame(IO, OpText, FirstPart, False);
  WriteFrame(IO, OpPing, MidPingBytes);
  WriteFrame(IO, OpContinuation, MiddlePart, False);
  WriteFrame(IO, OpContinuation, LastPart, True);
end;

procedure TBenchServer.StreamBench(const IO: TIdIOHandler; const Request: TBenchRequest);
begin
  const Opcode = IfThen(Request.IsText, OpText, OpBinary);
  var Payload: TBytes;
  SetLength(Payload, Request.Size);
  FillChar(Payload[0], Request.Size, Ord('x'));
  const Header = EncodeHeader(Opcode, Request.Size, True, False);
  const FrameLen = Length(Header) + Request.Size;
  const FramesPerBatch = Max(1, BatchSize div FrameLen);

  var Batch: TBytes;
  SetLength(Batch, FramesPerBatch * FrameLen);
  for var FrameIndex := 0 to FramesPerBatch - 1 do
  begin
    const Offset = FrameIndex * FrameLen;
    Move(Header[0], Batch[Offset], Length(Header));
    Move(Payload[0], Batch[Offset + Length(Header)], Request.Size);
  end;

  var Seq := 0;
  while Seq < Request.Count do
  begin
    const FramesInBatch = Min(FramesPerBatch, Request.Count - Seq);
    for var FrameIndex := 0 to FramesInBatch - 1 do
    begin
      const PayloadOffset = FrameIndex * FrameLen + Length(Header);
      WriteSequence(@Batch[PayloadOffset], Seq + FrameIndex, Request.IsText);
    end;
    IO.Write(TIdBytes(Batch), FramesInBatch * FrameLen);
    Inc(Seq, FramesInBatch);
  end;
end;

procedure TBenchServer.StreamCompressed(const IO: TIdIOHandler; const Request: TBenchRequest; const Deflater: TWsDeflater);
begin
  const Opcode = IfThen(Request.IsText, OpText, OpBinary);
  var Payload: TBytes;
  SetLength(Payload, Request.Size);
  FillChar(Payload[0], Request.Size, Ord('x'));

  var Batch: TBytes;
  SetLength(Batch, BatchSize);
  var BatchLen := 0;
  for var Seq := 0 to Request.Count - 1 do
  begin
    WriteSequence(PByte(Payload), Seq, Request.IsText);
    const Deflated = Deflater.Deflate(PByte(Payload), Request.Size);
    const Header = EncodeHeader(Opcode, Deflated.Len, True, True);
    const FrameLen = Length(Header) + Deflated.Len;
    const IsBatchFull = (BatchLen + FrameLen > Length(Batch));
    if IsBatchFull then
    begin
      IO.Write(TIdBytes(Batch), BatchLen);
      BatchLen := 0;
    end;
    Move(Header[0], Batch[BatchLen], Length(Header));
    Move(Deflated.Payload^, Batch[BatchLen + Length(Header)], Deflated.Len);
    Inc(BatchLen, FrameLen);
  end;

  const HasRemainder = (BatchLen > 0);
  if HasRemainder then
  begin
    IO.Write(TIdBytes(Batch), BatchLen);
  end;
end;

procedure TBenchServer.WriteFrame(const IO: TIdIOHandler; const Opcode: Byte; const Payload: TBytes; const Fin: Boolean; const Rsv1: Boolean);
begin
  const Header = EncodeHeader(Opcode, Length(Payload), Fin, Rsv1);
  const Frame = Header + Payload;
  IO.Write(TIdBytes(Frame));
end;

end.
