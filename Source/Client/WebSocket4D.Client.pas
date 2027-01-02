unit WebSocket4D.Client;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  WebSocket4D.Types,
  WebSocket4D.Client.MaskKeys,
  WebSocket4D.SpscQueue,
  WebSocket4D.Client.Url,
  WebSocket4D.Deflater,
  WebSocket4D.Reader,
  WebSocket4D.Deadline,
  WebSocket4D.Watchdog,
  WebSocket4D.Client.Transport,
  WebSocket4D.Platform,
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Factory;

type
  TWsCloseHandler = reference to procedure(const Code: Word; const Reason: string; const WasClean: Boolean);
  TWsErrorHandler = reference to procedure(const Error: Exception);
  TWsPongHandler = reference to procedure(const Payload: TBytes);

  /// High-throughput WebSocket client (RFC 6455).
  ///
  /// Threads:
  /// - Reader thread: owns the socket read side, parses frames, answers pings,
  ///   runs OnReaderMessage, and publishes messages to a lock-free SPSC queue.
  /// - Consumer: either your thread (DispatchMode = Poll: Drain, WaitPeek,
  ///   TryPeek/Release) or a built-in dispatch thread (DispatchMode = Thread)
  ///   that calls OnMessage. Messages are delivered in arrival order.
  /// - Send* may be called from any thread.
  ///
  /// The constructor takes the TLS backend (IWsTlsFactory, asked for a fresh session
  /// on every Connect) and the operating system (IWsPlatform: sockets, mask-key
  /// entropy, libzstd loading). TWsDefaults.CreateClient picks both for the platform
  /// the code is compiled for.
  TWebSocketClient = class
  private const
    DefaultQueueCapacity    = 4096;
    DefaultMaxQueueBytes    = 256 * 1024 * 1024;
    DefaultReceiveBuffer    = 256 * 1024;
    DefaultMaxMessageSize   = 64 * 1024 * 1024;
    DefaultConnectTimeout   = 10000;
    DefaultHandshakeTimeout = 15000;
    ShortestConnectTimeout  = 1;
    DefaultCloseTimeout     = 3000;
    DefaultDeflateMinSize   = 128;
    DispatchWaitMs          = 100;
    DeflateLevel            = 1;
    HeadTerminatorLen       = 4;

  private
    FUrl: string;
    FProtocols: string;
    FHeaders: TStringList;
    FTlsFactory: IWsTlsFactory;
    FPlatform: IWsPlatform;
    FTlsOptions: TWsTlsOptions;
    FDispatchMode: TWsDispatchMode;
    FConnectTimeout: Integer;
    FHandshakeTimeout: Integer;
    FCloseTimeout: Integer;
    FSendTimeout: Integer;
    FQueueCapacity: Integer;
    FMaxQueueBytes: Int64;
    FReceiveBufferSize: Integer;
    FMaxMessageSize: Integer;
    FValidateUtf8: Boolean;
    FUsePerMessageDeflate: Boolean;
    FTransportCompression: TWsTransportCompression;
    FMaxZstdWindowLog: Integer;
    FDeflateMinSize: Integer;

    FOnOpen: TProc;
    FOnMessage: TWsMessageProc;
    FOnReaderMessage: TWsMessageProc;
    FOnClose: TWsCloseHandler;
    FOnError: TWsErrorHandler;
    FOnPong: TWsPongHandler;

    FState: TWsState;
    FProtocol: string;
    FDeflate: TWsDeflateParams;
    FTransport: TWsTransport;
    FQueue: TWsSpscQueue;
    FReader: TWsFrameReader;
    FReaderThread: TThread;
    FReaderDone: TEvent;
    FDispatchThread: TThread;
    FReceiveBuffer: TBytes;
    FPendingLen: Integer;

    FSendLock: TCriticalSection;
    FSendBuffer: TBytes;
    FMaskKeys: TWsMaskKeys;
    FDeflater: TWsDeflater;

    FIsCloseSent: Boolean;
    FIsCloseReceived: Boolean;
    FIsCloseOverdue: Boolean;
    FCloseWatchdog: TWsWatchdog;
    FCloseCode: Word;
    FCloseReason: string;
    FWasClean: Boolean;

    procedure GuardTlsFactory(const TlsFactory: IWsTlsFactory);
    procedure GuardPlatform(const Platform: IWsPlatform);
    procedure GuardOptions;
    procedure GuardSizes;
    procedure GuardTimeouts;
    procedure GuardZstdWindowLog;
    procedure GuardCaFile;
    procedure GuardDispatchHandler;
    procedure GuardNotConnected;
    procedure SendGoingAway;
    procedure SendCloseWithinTimeout(const Code: Word; const Reason: string);
    procedure StartCloseDeadline;
    procedure EndOverdueClose;
    procedure ResetCloseState;
    procedure OpenConnection(const Url: TWsUrl);
    function TryOpenWithin(const Url: TWsUrl; const Deadline: TWsDeadline; const Watchdog: TWsWatchdog): Boolean;
    function TryConnectTransport(const Url: TWsUrl; const Deadline: TWsDeadline): Boolean;
    function TryPerformHandshake(const Url: TWsUrl; const Deadline: TWsDeadline): Boolean;
    function TryReadHandshakeHead(const Deadline: TWsDeadline; out Head: string): Boolean;
    function NewHandshakeTimeout: Exception;
    function ResolveTransportCompression(const Url: TWsUrl): TWsTransportCompression;
    class function RequestedTransportCompression(const Url: TWsUrl): TWsTransportCompression; static;
    procedure GuardCompressionLibrary(const Compression: TWsTransportCompression);
    procedure PrepareSession(const Compression: TWsTransportCompression);
    procedure CreateDeflater;
    procedure ConfigureReader(const Compression: TWsTransportCompression);
    procedure StartThreads;
    procedure ReadLoop;
    procedure ReadUntilClosed;
    function ReadTimeoutMs: Integer;
    procedure HandleControlFrame(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer);
    procedure NotifyPong(const Payload: PByte; const Len: Integer);
    procedure HandleCloseFrame(const Payload: PByte; const Len: Integer);
    procedure FailConnection(const Code: Word; const Reason: string);
    procedure FinishReader;
    procedure DispatchLoop;
    procedure DispatchAvailable;
    function IsOnOwnThread: Boolean;
    procedure SendCloseFrame(const Code: Word; const Reason: string);
    procedure SendFrame(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer);
    procedure WriteFrame(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer; const IsCompressed: Boolean);
    procedure GuardTransport;
    procedure NotifyClosed;
    procedure ReportError(const Error: Exception);
    procedure ReleaseConnection;
    function GetIsOpen: Boolean;
    function GetHeaders: TStrings;
    procedure SetOnMessage(const Value: TWsMessageProc);
    procedure SetOnReaderMessage(const Value: TWsMessageProc);

  public
    constructor Create(const TlsFactory: IWsTlsFactory; const Platform: IWsPlatform);
    destructor Destroy; override;

    procedure Connect; overload;
    procedure Connect(const Url: string); overload;
    procedure Close(const Code: Word = TWsCloseCode.Normal; const Reason: string = '');
    procedure Disconnect;

    /// Poll API (DispatchMode = Poll), consumer thread only. A peeked message
    /// stays valid until Release; Drain releases each message after Handler.
    function Drain(const Handler: TWsMessageProc; const MaxCount: Integer = MaxInt): Integer;
    function WaitPeek(out Msg: TWsMessage; const TimeoutMs: Cardinal): Boolean;
    function TryPeek(out Msg: TWsMessage): Boolean; inline;
    procedure Release; inline;

    procedure SendText(const Text: string);
    procedure SendTextUtf8(const Utf8: RawByteString); overload;
    procedure SendTextUtf8(const Utf8: PByte; const Len: Integer); overload;
    procedure SendBinary(const Bytes: TBytes); overload;
    procedure SendBinary(const Source: Pointer; const Len: Integer); overload;
    procedure Ping(const Payload: TBytes = nil);

    property Url: string read FUrl write FUrl;
    property Protocols: string read FProtocols write FProtocols;
    property Headers: TStrings read GetHeaders;
    property TlsOptions: TWsTlsOptions read FTlsOptions write FTlsOptions;
    property DispatchMode: TWsDispatchMode read FDispatchMode write FDispatchMode;
    /// Bounds the TCP connect, and each read of the TLS handshake.
    property ConnectTimeout: Integer read FConnectTimeout write FConnectTimeout;
    /// Deadline for the whole opening handshake: TCP connect, TLS handshake and the upgrade
    /// response together. Connect raises EWebSocketHandshakeError when it passes.
    property HandshakeTimeout: Integer read FHandshakeTimeout write FHandshakeTimeout;
    /// Deadline for the closing handshake, from the first Close frame this client sends or
    /// receives: when it passes, the connection ends and OnClose runs, whatever the server
    /// still sends. Applies when greater than zero.
    property CloseTimeout: Integer read FCloseTimeout write FCloseTimeout;
    /// Limit for a send the server does not take: the send raises EWebSocketTransportError
    /// and the connection ends.
    property SendTimeout: Integer read FSendTimeout write FSendTimeout;
    property QueueCapacity: Integer read FQueueCapacity write FQueueCapacity;
    /// Payload bytes the queue holds before the reader waits for the consumer. One message
    /// always fits, so the queue can hold MaxQueueBytes plus one message of MaxMessageSize.
    property MaxQueueBytes: Int64 read FMaxQueueBytes write FMaxQueueBytes;
    property ReceiveBufferSize: Integer read FReceiveBufferSize write FReceiveBufferSize;
    property MaxMessageSize: Integer read FMaxMessageSize write FMaxMessageSize;
    property ValidateUtf8: Boolean read FValidateUtf8 write FValidateUtf8;
    property UsePerMessageDeflate: Boolean read FUsePerMessageDeflate write FUsePerMessageDeflate;
    /// None: taken from compress=zlib-stream or compress=zstd-stream in the URL. ZstdStream
    /// needs libzstd.dll (see TWsZstdLoader); Connect fails before any network I/O without it.
    property TransportCompression: TWsTransportCompression read FTransportCompression write FTransportCompression;
    /// ZstdStream only: a frame whose window exceeds 2^MaxZstdWindowLog bytes closes the
    /// connection with 1009, before zstd allocates the window.
    property MaxZstdWindowLog: Integer read FMaxZstdWindowLog write FMaxZstdWindowLog;
    property DeflateMinSize: Integer read FDeflateMinSize write FDeflateMinSize;

    property State: TWsState read FState;
    property IsOpen: Boolean read GetIsOpen;
    property Protocol: string read FProtocol;
    property PerMessageDeflate: TWsDeflateParams read FDeflate;

    property OnOpen: TProc read FOnOpen write FOnOpen;
    /// Runs on the dispatch thread (DispatchMode = Thread). Assign it before Connect.
    property OnMessage: TWsMessageProc read FOnMessage write SetOnMessage;
    /// Runs on the reader thread before the message is queued. Keep it cheap and
    /// never block: it delays every message behind it. Assign it before Connect.
    property OnReaderMessage: TWsMessageProc read FOnReaderMessage write SetOnReaderMessage;
    /// Poll mode: reader thread. Dispatch mode: dispatch thread, after the last message.
    property OnClose: TWsCloseHandler read FOnClose write FOnClose;
    property OnError: TWsErrorHandler read FOnError write FOnError;
    /// Runs on the reader thread.
    property OnPong: TWsPongHandler read FOnPong write FOnPong;
  end;

implementation

uses
  System.Math,
  System.IOUtils,
  WebSocket4D.Exceptions,
  WebSocket4D.Mask,
  WebSocket4D.FrameHeader,
  WebSocket4D.ClosePayload,
  WebSocket4D.Client.Handshake,
  WebSocket4D.Client.Handshake.Types,
  WebSocket4D.Reader.Types,
  WebSocket4D.Zstd.Types,
  WebSocket4D.Zstd.Loader,
  WebSocket4D.Tls.Session;

const
  AlreadyConnectedMessage    = 'WebSocket is already connected';
  NotOpenMessage             = 'WebSocket is not open';
  HandshakeTimeoutMessage    = 'Handshake did not complete within %d ms';
  InvalidTimeoutMessage      = 'HandshakeTimeout and SendTimeout must be greater than zero';
  InvalidWindowLogMessage    = 'MaxZstdWindowLog must be between %d and %d';
  CaFileNotFoundMessage      = 'TlsOptions.CaFile "%s" does not exist';
  HandshakeClosedMessage     = 'Connection closed during handshake';
  OwnThreadMessage           = 'Disconnect cannot be called from the reader or dispatch thread';
  UnexpectedControlMessage   = 'Unexpected control opcode %d';
  NoUrlMessage               = 'No URL set';
  NoTlsFactoryMessage        = 'A TLS factory is required';
  NoPlatformMessage          = 'A platform is required';
  InvalidSizesMessage        = 'MaxMessageSize, ReceiveBufferSize, QueueCapacity and MaxQueueBytes must be greater than zero';
  InvalidCloseCodeMessage    = 'Close code %d may not be sent (RFC 6455 7.4)';
  PingTooLongMessage         = 'Ping payload exceeds %d bytes';
  ConnectionLostMessage      = 'Connection lost';
  CompressParameter          = 'compress';
  ZlibStreamValue            = 'zlib-stream';
  ZstdStreamValue            = 'zstd-stream';
  CompressionConflictMessage = 'TransportCompression disagrees with the compress parameter in the URL';
  NoMessageHandlerMessage    = 'DispatchMode Thread needs an OnMessage handler; without one, received messages would be discarded';
  HandlerChangeMessage       = 'OnMessage and OnReaderMessage cannot be assigned while connected; call Disconnect first';
  ReaderThreadName           = 'WebSocket4D.Reader';
  DispatchThreadName         = 'WebSocket4D.Dispatch';

{ TWebSocketClient }

constructor TWebSocketClient.Create(const TlsFactory: IWsTlsFactory; const Platform: IWsPlatform);
begin
  inherited Create;
  GuardTlsFactory(TlsFactory);
  GuardPlatform(Platform);
  FTlsFactory        := TlsFactory;
  FPlatform          := Platform;
  FHeaders           := TStringList.Create;
  FSendLock          := TCriticalSection.Create;
  FReaderDone        := TEvent.Create(nil, True, True, '');
  FConnectTimeout    := DefaultConnectTimeout;
  FHandshakeTimeout  := DefaultHandshakeTimeout;
  FCloseTimeout      := DefaultCloseTimeout;
  FSendTimeout       := TWsTransport.DefaultSendTimeoutMs;
  FQueueCapacity     := DefaultQueueCapacity;
  FMaxQueueBytes     := DefaultMaxQueueBytes;
  FReceiveBufferSize := DefaultReceiveBuffer;
  FMaxMessageSize    := DefaultMaxMessageSize;
  FMaxZstdWindowLog  := TWsZstdWindowLog.DefaultLimit;
  FDeflateMinSize    := DefaultDeflateMinSize;
  FValidateUtf8      := True;

  FTlsOptions.VerifyPeer := True;
  FMaskKeys.Init(Platform);
end;

destructor TWebSocketClient.Destroy;
begin
  SendGoingAway;
  Disconnect;
  FDeflater.Free;
  FReader.Free;
  FQueue.Free;
  FSendLock.Free;
  FReaderDone.Free;
  FHeaders.Free;
  inherited;
end;

procedure TWebSocketClient.GuardTlsFactory(const TlsFactory: IWsTlsFactory);
begin
  if not Assigned(TlsFactory) then
    raise EWebSocketError.Create(NoTlsFactoryMessage);
end;

procedure TWebSocketClient.GuardPlatform(const Platform: IWsPlatform);
begin
  if not Assigned(Platform) then
    raise EWebSocketError.Create(NoPlatformMessage);
end;

procedure TWebSocketClient.SendGoingAway;
begin
  const CanSendClose = (IsOpen and not IsOnOwnThread);
  if not CanSendClose then
    Exit;

  SendCloseWithinTimeout(TWsCloseCode.GoingAway, '');
end;

procedure TWebSocketClient.SendCloseWithinTimeout(const Code: Word; const Reason: string);
begin
  // A send that the server does not take keeps the send lock, and the Close frame waits behind
  // it. The close deadline ends the connection instead, which fails both sends.
  StartCloseDeadline;
  try
    SendCloseFrame(Code, Reason);
  except
    on E: EWebSocketError do
      ReportError(E);
  end;
end;

procedure TWebSocketClient.StartCloseDeadline;
begin
  const HasDeadline = (FCloseTimeout > 0);
  const IsStarted = Assigned(FCloseWatchdog);
  const NeedsWatchdog = (HasDeadline and not IsStarted);
  if not NeedsWatchdog then
    Exit;

  // Thread ownership: Close on an application thread and a Close frame on the reader thread may
  // both get here. The first watchdog stays until ReleaseConnection; the other one is freed.
  const Watchdog = TWsWatchdog.Create(FCloseTimeout, EndOverdueClose);
  const Existing = TInterlocked.CompareExchange<TWsWatchdog>(FCloseWatchdog, Watchdog, nil);
  const IsStartedElsewhere = Assigned(Existing);
  if IsStartedElsewhere then
  begin
    Watchdog.Free;
  end;
end;

procedure TWebSocketClient.EndOverdueClose;
begin
  FIsCloseOverdue := True;
  FTransport.Shutdown;
end;

procedure TWebSocketClient.GuardOptions;
begin
  GuardSizes;
  GuardTimeouts;
  GuardZstdWindowLog;
  GuardCaFile;
end;

procedure TWebSocketClient.GuardSizes;
begin
  const HasPositiveSizes = ((FMaxMessageSize > 0) and (FReceiveBufferSize > 0) and (FQueueCapacity > 0) and (FMaxQueueBytes > 0));
  if not HasPositiveSizes then
    raise EWebSocketError.Create(InvalidSizesMessage);
end;

procedure TWebSocketClient.GuardTimeouts;
begin
  const HasPositiveTimeouts = ((FHandshakeTimeout > 0) and (FSendTimeout > 0));
  if not HasPositiveTimeouts then
    raise EWebSocketError.Create(InvalidTimeoutMessage);
end;

procedure TWebSocketClient.GuardZstdWindowLog;
begin
  const IsInRange = ((FMaxZstdWindowLog >= TWsZstdWindowLog.Lowest) and
                     (FMaxZstdWindowLog <= TWsZstdWindowLog.Highest));
  if not IsInRange then
    raise EWebSocketError.CreateFmt(InvalidWindowLogMessage, [TWsZstdWindowLog.Lowest, TWsZstdWindowLog.Highest]);
end;

procedure TWebSocketClient.GuardCaFile;
begin
  const CaFile = FTlsOptions.CaFile;
  if CaFile.Trim.IsEmpty then
    Exit;

  const IsFound = TFile.Exists(CaFile);
  if not IsFound then
    raise EWebSocketError.CreateFmt(CaFileNotFoundMessage, [CaFile]);
end;

procedure TWebSocketClient.GuardDispatchHandler;
begin
  const IsDispatchThread = (FDispatchMode = TWsDispatchMode.Thread);
  const HasHandler = Assigned(FOnMessage);
  const IsHandlerMissing = (IsDispatchThread and not HasHandler);
  if IsHandlerMissing then
    raise EWebSocketError.Create(NoMessageHandlerMessage);
end;

procedure TWebSocketClient.GuardNotConnected;
begin
  // Thread ownership: the reader and dispatch threads call the handlers without holding a
  // reference, so a handler may only change while neither thread exists. Not State: in Thread
  // mode State is Closed before the dispatch thread has handled the last queued messages. The
  // threads stay assigned until Disconnect or the next Connect frees them.
  const IsConnected = Assigned(FReaderThread);
  if IsConnected then
    raise EWebSocketError.Create(HandlerChangeMessage);
end;

procedure TWebSocketClient.Connect(const Url: string);
begin
  FUrl := Url;
  Connect;
end;

procedure TWebSocketClient.Connect;
begin
  const IsIdle = (FState = TWsState.Closed);
  if not IsIdle then
    raise EWebSocketError.Create(AlreadyConnectedMessage);
  if FUrl.IsEmpty then
    raise EWebSocketError.Create(NoUrlMessage);
  GuardOptions;
  GuardDispatchHandler;
  TWsHandshake.GuardHeaders(FHeaders);
  TWsHandshake.GuardProtocols(FProtocols);

  ReleaseConnection;
  const ParsedUrl = TWsUrl.Parse(FUrl);
  const Compression = ResolveTransportCompression(ParsedUrl);
  GuardCompressionLibrary(Compression);
  ResetCloseState;
  try
    OpenConnection(ParsedUrl);
    PrepareSession(Compression);
  except
    FState := TWsState.Closed;
    ReleaseConnection;
    raise;
  end;

  FState := TWsState.Open;
  StartThreads;
  if Assigned(FOnOpen) then
  begin
    FOnOpen();
  end;
end;

function TWebSocketClient.ResolveTransportCompression(const Url: TWsUrl): TWsTransportCompression;
begin
  const Requested = RequestedTransportCompression(Url);
  const IsRequestedByUrl = (Requested <> TWsTransportCompression.None);
  const IsSetByProperty = (FTransportCompression <> TWsTransportCompression.None);
  if not IsRequestedByUrl then
    Exit(FTransportCompression);
  if not IsSetByProperty then
    Exit(Requested);

  const IsConflict = (Requested <> FTransportCompression);
  if IsConflict then
    raise EWebSocketError.Create(CompressionConflictMessage);

  Result := Requested;
end;

class function TWebSocketClient.RequestedTransportCompression(const Url: TWsUrl): TWsTransportCompression;
begin
  var Value: string;
  const HasCompress = Url.TryGetQueryValue(CompressParameter, Value);
  const IsZlibStream = (HasCompress and SameText(Value, ZlibStreamValue));
  const IsZstdStream = (HasCompress and SameText(Value, ZstdStreamValue));
  if IsZlibStream then
  begin
    Result := TWsTransportCompression.ZlibStream;
  end
  else if IsZstdStream then
  begin
    Result := TWsTransportCompression.ZstdStream;
  end
  else
  begin
    Result := TWsTransportCompression.None;
  end;
end;

procedure TWebSocketClient.GuardCompressionLibrary(const Compression: TWsTransportCompression);
begin
  const IsZstdStream = (Compression = TWsTransportCompression.ZstdStream);
  if IsZstdStream then
  begin
    TWsZstdLoader.Ensure(FPlatform.Libraries);
  end;
end;

procedure TWebSocketClient.ResetCloseState;
begin
  FState           := TWsState.Connecting;
  FIsCloseSent     := False;
  FIsCloseReceived := False;
  FIsCloseOverdue  := False;
  FWasClean        := False;
  FCloseCode       := TWsCloseCode.Abnormal;
  FCloseReason     := '';
  SetLength(FReceiveBuffer, FReceiveBufferSize);
end;

procedure TWebSocketClient.OpenConnection(const Url: TWsUrl);
begin
  const Deadline = TWsDeadline.Start(FHandshakeTimeout);
  FTransport := TWsTransport.Create(FPlatform);
  FTransport.SendTimeoutMs := FSendTimeout;
  // The watchdog cuts off what no read timeout covers, such as a TLS handshake that trickles in:
  // Shutdown makes the blocked call fail, and the expired deadline turns that into a timeout.
  const Watchdog = TWsWatchdog.Create(FHandshakeTimeout, FTransport.Shutdown);
  try
    const IsCompleted = TryOpenWithin(Url, Deadline, Watchdog);
    Watchdog.Disarm;
    const IsTimedOut = (not IsCompleted or Watchdog.HasFired);
    if IsTimedOut then
      raise NewHandshakeTimeout;
  finally
    Watchdog.Free;
  end;
end;

function TWebSocketClient.TryOpenWithin(const Url: TWsUrl; const Deadline: TWsDeadline; const Watchdog: TWsWatchdog): Boolean;
begin
  Result := False;
  try
    const IsConnected = TryConnectTransport(Url, Deadline);
    if IsConnected then
    begin
      Result := TryPerformHandshake(Url, Deadline);
    end;
  except
    on E: Exception do
    begin
      Watchdog.Disarm;
      const IsTimedOut = (Watchdog.HasFired or Deadline.IsExpired);
      if not IsTimedOut then
        raise;

      const Error = NewHandshakeTimeout;
      Exception.RaiseOuterException(Error);
    end;
  end;
end;

function TWebSocketClient.TryConnectTransport(const Url: TWsUrl; const Deadline: TWsDeadline): Boolean;
begin
  var TlsSession: IWsTlsSession := nil;
  if Url.IsSecure then
  begin
    TlsSession := FTlsFactory.CreateSession(FTlsOptions);
  end;

  if Deadline.IsExpired then
    Exit(False);

  // Indy reads a timeout of 0 as infinite, so the deadline may shorten the wait but never to 0.
  const RemainingMs = Deadline.RemainingMs;
  const BoundedMs = Min(FConnectTimeout, RemainingMs);
  const TimeoutMs = Max(ShortestConnectTimeout, BoundedMs);
  FTransport.Connect(Url.Host, Url.Port, TimeoutMs, TlsSession);
  Result := True;
end;

function TWebSocketClient.TryPerformHandshake(const Url: TWsUrl; const Deadline: TWsDeadline): Boolean;
begin
  const Handshake = TWsHandshake.Create(Url, FProtocols, FHeaders, FUsePerMessageDeflate);
  try
    const Request = Handshake.BuildRequest;
    FTransport.Write(PByte(Request), Length(Request));

    var Head: string;
    Result := TryReadHandshakeHead(Deadline, Head);
    if not Result then
      Exit;

    const Response = Handshake.ParseResponse(Head);
    FProtocol := Response.Protocol;
    FDeflate  := Response.Deflate;
  finally
    Handshake.Free;
  end;
end;

function TWebSocketClient.TryReadHandshakeHead(const Deadline: TWsDeadline; out Head: string): Boolean;
begin
  Head := '';
  FPendingLen := 0;
  var HeadLen := 0;
  while HeadLen = 0 do
  begin
    const FreeSpace = Length(FReceiveBuffer) - FPendingLen;
    const RemainingMs = Deadline.RemainingMs;
    const Count = FTransport.Read(@FReceiveBuffer[FPendingLen], FreeSpace, RemainingMs);
    const IsTimedOut = (Count < 0);
    const IsClosed = (Count = 0);
    if IsTimedOut then
      Exit(False);
    if IsClosed then
      raise EWebSocketHandshakeError.Create(HandshakeClosedMessage);

    Inc(FPendingLen, Count);
    HeadLen := TWsHandshake.FindHeadEnd(PByte(FReceiveBuffer), FPendingLen);
  end;

  Head := TEncoding.ASCII.GetString(FReceiveBuffer, 0, HeadLen - HeadTerminatorLen);
  Dec(FPendingLen, HeadLen);
  const HasFrameBytes = (FPendingLen > 0);
  if HasFrameBytes then
  begin
    Move(FReceiveBuffer[HeadLen], FReceiveBuffer[0], FPendingLen);
  end;
  Result := True;
end;

function TWebSocketClient.NewHandshakeTimeout: Exception;
begin
  Result := EWebSocketHandshakeError.CreateFmt(HandshakeTimeoutMessage, [FHandshakeTimeout]);
end;

procedure TWebSocketClient.PrepareSession(const Compression: TWsTransportCompression);
begin
  CreateDeflater;
  if not Assigned(FQueue) then
  begin
    FQueue  := TWsSpscQueue.Create(FQueueCapacity, FMaxQueueBytes);
    FReader := TWsFrameReader.Create(FQueue);
    FReader.OnControl := HandleControlFrame;
  end;
  FQueue.Clear;
  ConfigureReader(Compression);
end;

procedure TWebSocketClient.CreateDeflater;
begin
  FreeAndNil(FDeflater);
  if not FDeflate.IsEnabled then
    Exit;

  FDeflater := TWsDeflater.Create(-FDeflate.ClientMaxWindowBits, DeflateLevel);
end;

procedure TWebSocketClient.ConfigureReader(const Compression: TWsTransportCompression);
begin
  var Options: TWsReaderOptions;
  Options.MaxMessageSize       := FMaxMessageSize;
  Options.ValidateUtf8         := FValidateUtf8;
  Options.TransportCompression := Compression;
  Options.MaxZstdWindowLog     := FMaxZstdWindowLog;
  Options.Deflate              := FDeflate;
  FReader.Configure(Options);
  FReader.OnMessage := FOnReaderMessage;
end;

procedure TWebSocketClient.StartThreads;
begin
  FReaderDone.ResetEvent;
  FReaderThread := TThread.CreateAnonymousThread(ReadLoop);
  FReaderThread.FreeOnTerminate := False;
  FReaderThread.Start;

  const IsDispatchThread = (FDispatchMode = TWsDispatchMode.Thread);
  if IsDispatchThread then
  begin
    FDispatchThread := TThread.CreateAnonymousThread(DispatchLoop);
    FDispatchThread.FreeOnTerminate := False;
    FDispatchThread.Start;
  end;
end;

procedure TWebSocketClient.ReadLoop;
begin
  TThread.NameThreadForDebugging(ReaderThreadName);
  try
    const HasPendingFrames = (FPendingLen > 0);
    if HasPendingFrames then
    begin
      FReader.Feed(PByte(FReceiveBuffer), FPendingLen);
      FPendingLen := 0;
    end;
    ReadUntilClosed;
  except
    on E: EWebSocketProtocolError do
      FailConnection(E.CloseCode, E.Message);
    on E: EWebSocketCancelled do
      FCloseReason := E.Message;
    on E: Exception do
    begin
      const IsClosing = (FIsCloseSent or FIsCloseReceived);
      if not IsClosing then
      begin
        ReportError(E);
      end;
      FCloseReason := E.Message;
    end;
  end;
  FinishReader;
  FReaderDone.SetEvent;
end;

procedure TWebSocketClient.ReadUntilClosed;
begin
  const Buffer = PByte(FReceiveBuffer);
  const Capacity = Length(FReceiveBuffer);
  while True do
  begin
    FQueue.WakeConsumer;
    const Count = FTransport.Read(Buffer, Capacity, ReadTimeoutMs);
    const IsTimedOut = (Count < 0);
    if IsTimedOut then
    begin
      FIsCloseOverdue := True;
    end;
    const IsEnded = (Count <= 0);
    if IsEnded then
      Break;
    FReader.Feed(Buffer, Count);
  end;
end;

function TWebSocketClient.ReadTimeoutMs: Integer;
begin
  const IsClosing = (FIsCloseSent or FIsCloseReceived);
  if IsClosing then
  begin
    Result := FCloseTimeout;
  end
  else
  begin
    Result := TWsLimits.WaitForever;
  end;
end;

procedure TWebSocketClient.HandleControlFrame(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer);
begin
  case Opcode of
    TWsOpcode.Ping  : SendFrame(TWsOpcode.Pong, Payload, Len);
    TWsOpcode.Pong  : NotifyPong(Payload, Len);
    TWsOpcode.Close : HandleCloseFrame(Payload, Len);
  else
    raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.ProtocolError, UnexpectedControlMessage, [Ord(Opcode)]);
  end;
end;

procedure TWebSocketClient.NotifyPong(const Payload: PByte; const Len: Integer);
begin
  if not Assigned(FOnPong) then
    Exit;

  var Bytes: TBytes;
  SetLength(Bytes, Len);
  const HasPayload = (Len > 0);
  if HasPayload then
  begin
    Move(Payload^, Bytes[0], Len);
  end;
  FOnPong(Bytes);
end;

procedure TWebSocketClient.HandleCloseFrame(const Payload: PByte; const Len: Integer);
begin
  const ClosePayload = TWsClosePayload.Decode(Payload, Len);
  FIsCloseReceived := True;
  FCloseCode       := ClosePayload.Code;
  FCloseReason     := ClosePayload.Reason;
  FWasClean        := True;
  const WasOpen = (FState = TWsState.Open);
  if WasOpen then
  begin
    FState := TWsState.Closing;
  end;
  StartCloseDeadline;

  // RFC 6455 5.5.1: answer with a Close frame, echoing the status code.
  if not FIsCloseSent then
  begin
    const HasNoStatus = (ClosePayload.Code = TWsCloseCode.NoStatus);
    const EchoCode = IfThen(HasNoStatus, TWsCloseCode.Normal, ClosePayload.Code);
    SendCloseFrame(EchoCode, '');
  end;
end;

procedure TWebSocketClient.FailConnection(const Code: Word; const Reason: string);
begin
  FCloseCode   := Code;
  FCloseReason := Reason;
  FWasClean    := False;
  if FIsCloseSent then
    Exit;

  SendCloseWithinTimeout(Code, Reason);
end;

procedure TWebSocketClient.FinishReader;
begin
  const HasMissedServerClose = (FIsCloseOverdue and not FIsCloseReceived and FCloseReason.IsEmpty);
  if HasMissedServerClose then
  begin
    FCloseReason := ConnectionLostMessage;
  end;

  FState := TWsState.Closed;
  FTransport.Shutdown;
  FReader.Cancel;
  FQueue.Shutdown;
  const IsPollMode = (FDispatchMode = TWsDispatchMode.Poll);
  if IsPollMode then
  begin
    NotifyClosed;
  end;
end;

procedure TWebSocketClient.DispatchLoop;
begin
  TThread.NameThreadForDebugging(DispatchThreadName);
  while True do
  begin
    var Msg: TWsMessage;
    const HasMessage = FQueue.WaitPeek(Msg, DispatchWaitMs);
    const IsDrained = (not HasMessage and FQueue.IsShutdown and not FQueue.TryPeek(Msg));
    if HasMessage then
    begin
      DispatchAvailable;
    end
    else if IsDrained then
    begin
      Break;
    end;
  end;
  NotifyClosed;
end;

procedure TWebSocketClient.DispatchAvailable;
begin
  var Msg: TWsMessage;
  while FQueue.TryPeek(Msg) do
  begin
    try
      if Assigned(FOnMessage) then
      begin
        FOnMessage(Msg);
      end;
    except
      on E: Exception do
        ReportError(E);
    end;
    FQueue.Release;
  end;
end;

procedure TWebSocketClient.Close(const Code: Word; const Reason: string);
begin
  const IsValidCode = TWsCloseCode.IsValidOnWire(Code);
  if not IsValidCode then
    raise EWebSocketError.CreateFmt(InvalidCloseCodeMessage, [Code]);
  if not IsOpen then
    Exit;

  FState     := TWsState.Closing;
  FCloseCode := Code;
  SendCloseWithinTimeout(Code, Reason);

  if IsOnOwnThread then
    Exit;

  const WaitResult = FReaderDone.WaitFor(FCloseTimeout);
  const IsReaderFinished = (WaitResult = TWaitResult.wrSignaled);
  if not IsReaderFinished then
  begin
    FIsCloseOverdue := True;
  end;
  Disconnect;
end;

procedure TWebSocketClient.Disconnect;
begin
  if not Assigned(FTransport) then
    Exit;
  if IsOnOwnThread then
    raise EWebSocketError.Create(OwnThreadMessage);

  FTransport.Shutdown;
  if Assigned(FReader) then
  begin
    FReader.Cancel;
  end;
  if Assigned(FReaderThread) then
  begin
    FReaderThread.WaitFor;
  end;
  if Assigned(FDispatchThread) then
  begin
    FDispatchThread.WaitFor;
  end;
  ReleaseConnection;
  FState := TWsState.Closed;
end;

function TWebSocketClient.IsOnOwnThread: Boolean;
begin
  const Current = TThread.CurrentThread;
  const CurrentId = Current.ThreadID;
  const IsReader = (Assigned(FReaderThread) and (FReaderThread.ThreadID = CurrentId));
  const IsDispatcher = (Assigned(FDispatchThread) and (FDispatchThread.ThreadID = CurrentId));
  Result := IsReader or IsDispatcher;
end;

function TWebSocketClient.Drain(const Handler: TWsMessageProc; const MaxCount: Integer): Integer;
begin
  Result := 0;
  var Msg: TWsMessage;
  while (Result < MaxCount) and TryPeek(Msg) do
  begin
    Handler(Msg);
    FQueue.Release;
    Inc(Result);
  end;
end;

function TWebSocketClient.WaitPeek(out Msg: TWsMessage; const TimeoutMs: Cardinal): Boolean;
begin
  Result := (Assigned(FQueue) and FQueue.WaitPeek(Msg, TimeoutMs));
end;

function TWebSocketClient.TryPeek(out Msg: TWsMessage): Boolean;
begin
  Result := (Assigned(FQueue) and FQueue.TryPeek(Msg));
end;

procedure TWebSocketClient.Release;
begin
  FQueue.Release;
end;

procedure TWebSocketClient.SendText(const Text: string);
begin
  const Utf8 = TEncoding.UTF8.GetBytes(Text);
  SendFrame(TWsOpcode.Text, PByte(Utf8), Length(Utf8));
end;

procedure TWebSocketClient.SendTextUtf8(const Utf8: RawByteString);
begin
  SendFrame(TWsOpcode.Text, PByte(Utf8), Length(Utf8));
end;

procedure TWebSocketClient.SendTextUtf8(const Utf8: PByte; const Len: Integer);
begin
  SendFrame(TWsOpcode.Text, Utf8, Len);
end;

procedure TWebSocketClient.SendBinary(const Bytes: TBytes);
begin
  SendFrame(TWsOpcode.Binary, PByte(Bytes), Length(Bytes));
end;

procedure TWebSocketClient.SendBinary(const Source: Pointer; const Len: Integer);
begin
  SendFrame(TWsOpcode.Binary, Source, Len);
end;

procedure TWebSocketClient.Ping(const Payload: TBytes);
begin
  const IsTooLong = (Length(Payload) > TWsLimits.MaxControlPayload);
  if IsTooLong then
    raise EWebSocketError.CreateFmt(PingTooLongMessage, [TWsLimits.MaxControlPayload]);
  SendFrame(TWsOpcode.Ping, PByte(Payload), Length(Payload));
end;

procedure TWebSocketClient.SendCloseFrame(const Code: Word; const Reason: string);
begin
  const Payload = TWsClosePayload.Encode(Code, Reason);
  SendFrame(TWsOpcode.Close, PByte(Payload), Length(Payload));
end;

procedure TWebSocketClient.SendFrame(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer);
begin
  const IsControl = (Ord(Opcode) >= Ord(TWsOpcode.Close));
  FSendLock.Enter;
  try
    // RFC 6455 5.5.1 / 7.1.3: one Close frame only, and no data frames after it. Checked under
    // the send lock, because FailConnection sends Close while the state is still Open.
    const IsClose = (Opcode = TWsOpcode.Close);
    const IsSecondClose = (IsClose and FIsCloseSent);
    if IsSecondClose then
      Exit;

    const IsClosing = (FState = TWsState.Closing);
    const IsDataAfterClose = (not IsControl and FIsCloseSent);
    const CanSend = ((IsOpen or (IsControl and IsClosing) or IsClose) and not IsDataAfterClose);
    if not CanSend then
      raise EWebSocketError.Create(NotOpenMessage);
    GuardTransport;

    if IsClose then
    begin
      FIsCloseSent := True;
    end;

    const ShouldCompress = (Assigned(FDeflater) and not IsControl and (Len >= FDeflateMinSize));
    if ShouldCompress then
    begin
      const Compressed = FDeflater.Deflate(Payload, Len);
      if FDeflate.ClientNoContextTakeover then
      begin
        FDeflater.Reset;
      end;
      WriteFrame(Opcode, Compressed.Payload, Compressed.Len, True);
    end
    else
    begin
      WriteFrame(Opcode, Payload, Len, False);
    end;
  finally
    FSendLock.Leave;
  end;
end;

procedure TWebSocketClient.WriteFrame(const Opcode: TWsOpcode; const Payload: PByte; const Len: Integer; const IsCompressed: Boolean);
begin
  const Needed = TWsFrameHeader.MaxHeaderLen + Len;
  const NeedsGrow = (Length(FSendBuffer) < Needed);
  if NeedsGrow then
  begin
    SetLength(FSendBuffer, Needed);
  end;

  const Key = FMaskKeys.Next;
  const Buffer = PByte(FSendBuffer);
  const HeaderLen = TWsFrameHeader.EncodeMasked(Buffer, Ord(Opcode), True, IsCompressed, Len, Key);
  TWsMask.CopyMasked(Payload, Buffer + HeaderLen, Len, Key);
  FTransport.Write(Buffer, HeaderLen + Len);
end;

procedure TWebSocketClient.GuardTransport;
begin
  if not Assigned(FTransport) then
    raise EWebSocketError.Create(NotOpenMessage);
end;

procedure TWebSocketClient.NotifyClosed;
begin
  if Assigned(FOnClose) then
  begin
    FOnClose(FCloseCode, FCloseReason, FWasClean);
  end;
end;

procedure TWebSocketClient.ReportError(const Error: Exception);
begin
  if Assigned(FOnError) then
  begin
    FOnError(Error);
  end;
end;

procedure TWebSocketClient.ReleaseConnection;
begin
  FreeAndNil(FReaderThread);
  FreeAndNil(FDispatchThread);
  FreeAndNil(FCloseWatchdog);
  FreeAndNil(FTransport);
end;

function TWebSocketClient.GetIsOpen: Boolean;
begin
  Result := FState = TWsState.Open;
end;

function TWebSocketClient.GetHeaders: TStrings;
begin
  Result := FHeaders;
end;

procedure TWebSocketClient.SetOnMessage(const Value: TWsMessageProc);
begin
  GuardNotConnected;
  FOnMessage := Value;
end;

procedure TWebSocketClient.SetOnReaderMessage(const Value: TWsMessageProc);
begin
  GuardNotConnected;
  FOnReaderMessage := Value;
end;

end.
