unit WebSocket4D.Zstd.Inflater;

interface

uses
  System.SysUtils,
  WebSocket4D.Zstd.Types;

type
  /// Streaming zstd decompressor for Discord compress=zstd-stream: one zstd frame spans the whole
  /// connection, and the gateway flushes after every message, so each WebSocket message
  /// decompresses to exactly one payload with the context kept between messages.
  TWsZstdInflater = class
  private
    FContext: PWsZstdDContext;
    FMaxWindowLog: Integer;

    procedure LimitWindow;
    procedure CheckResult(const Code: NativeUInt);
    procedure RaiseWindowTooLarge;

  public
    /// MaxWindowLog caps the window a frame may declare at 2^MaxWindowLog bytes; a larger frame
    /// raises EWebSocketProtocolError with close code 1009.
    constructor Create(const MaxWindowLog: Integer);
    destructor Destroy; override;

    procedure Reset;
    procedure Inflate(const Source: PByte; const Count: Integer; var Buffer: TBytes; var Len: Integer; const MaxLen: Integer);
  end;

implementation

uses
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.OutputBuffer,
  WebSocket4D.Zstd.Loader;

const
  NoContextMessage      = 'Cannot create a zstd decompression context';
  InflateFailedMessage  = 'zstd decompression failed: %s';
  WindowLimitMessage    = 'Cannot limit the zstd window to 2^%d bytes: %s';
  WindowTooLargeMessage = 'zstd frame needs a window larger than %d bytes (MaxZstdWindowLog %d)';

{ TWsZstdInflater }

constructor TWsZstdInflater.Create(const MaxWindowLog: Integer);
begin
  inherited Create;
  FMaxWindowLog := MaxWindowLog;
  TWsZstdLoader.GuardLoaded;
  FContext := TWsZstdLoader.CreateDContext();
  if not Assigned(FContext) then
    raise EWebSocketError.Create(NoContextMessage);

  LimitWindow;
end;

destructor TWsZstdInflater.Destroy;
begin
  if Assigned(FContext) then
  begin
    TWsZstdLoader.FreeDContext(FContext);
  end;
  inherited;
end;

procedure TWsZstdInflater.LimitWindow;
begin
  // ZSTD_d_windowLogMax survives ZSTD_DCtx_reset with ZSTD_reset_session_only, so Reset keeps it.
  const Code = TWsZstdLoader.SetDContextParameter(FContext, TWsZstdDParameter.WindowLogMax, FMaxWindowLog);
  const IsError = (TWsZstdLoader.IsError(Code) <> 0);
  if IsError then
  begin
    const ErrorName = TWsZstdLoader.GetErrorName(Code);
    const ErrorText = string(AnsiString(ErrorName));
    raise EWebSocketError.CreateFmt(WindowLimitMessage, [FMaxWindowLog, ErrorText]);
  end;
end;

procedure TWsZstdInflater.Reset;
begin
  const Code = TWsZstdLoader.ResetDContext(FContext, TWsZstdResetDirective.SessionOnly);
  CheckResult(Code);
end;

procedure TWsZstdInflater.Inflate(const Source: PByte; const Count: Integer; var Buffer: TBytes; var Len: Integer; const MaxLen: Integer);
begin
  var Input: TWsZstdInBuffer;
  Input.Source   := Source;
  Input.Size     := Count;
  Input.Position := 0;

  var IsDrained := False;
  while not IsDrained do
  begin
    TWsOutputBuffer.EnsureFreeSpace(Buffer, Len, Count);

    var Output: TWsZstdOutBuffer;
    Output.Destination := @Buffer[Len];
    Output.Size        := TWsOutputBuffer.WritableCount(Buffer, Len, MaxLen);
    Output.Position    := 0;
    const Code = TWsZstdLoader.DecompressStream(FContext, @Output, @Input);
    Inc(Len, Integer(Output.Position));
    CheckResult(Code);
    TWsOutputBuffer.GuardMaxLen(Len, MaxLen);

    // Output left unfilled means zstd holds nothing back; with all input consumed the flushed
    // message is complete.
    const IsInputConsumed = (Input.Position = Input.Size);
    const HasOutputRoom = (Output.Position < Output.Size);
    IsDrained := (IsInputConsumed and HasOutputRoom);
  end;
end;

procedure TWsZstdInflater.CheckResult(const Code: NativeUInt);
begin
  const IsError = (TWsZstdLoader.IsError(Code) <> 0);
  if not IsError then
    Exit;

  const ErrorCode = TWsZstdLoader.GetErrorCode(Code);
  const IsWindowTooLarge = (ErrorCode = TWsZstdErrorCode.FrameWindowTooLarge);
  if IsWindowTooLarge then
    RaiseWindowTooLarge;

  const ErrorName = TWsZstdLoader.GetErrorName(Code);
  const ErrorText = string(AnsiString(ErrorName));
  raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.InvalidPayload, InflateFailedMessage, [ErrorText]);
end;

procedure TWsZstdInflater.RaiseWindowTooLarge;
begin
  const WindowLimit = Int64(1) shl FMaxWindowLog;
  raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.TooBig, WindowTooLargeMessage, [WindowLimit, FMaxWindowLog]);
end;

end.
