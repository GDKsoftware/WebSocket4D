unit WebSocket4D.Types;

{$SCOPEDENUMS ON}

interface

uses
  System.SysUtils;

type
  TWsOpcode = (
    Continuation = $0,
    Text         = $1,
    Binary       = $2,
    Close        = $8,
    Ping         = $9,
    Pong         = $A
  );

  TWsState = (
    Closed,
    Connecting,
    Open,
    Closing
  );

  TWsDispatchMode = (
    Poll,
    Thread
  );

  /// Discord transport compression: one compressed stream over the whole connection.
  TWsTransportCompression = (
    None,
    ZlibStream,
    ZstdStream
  );

  /// RFC 6455 7.4 status codes.
  TWsCloseCode = record
  public const
    Normal          = 1000;
    GoingAway       = 1001;
    ProtocolError   = 1002;
    Unsupported     = 1003;
    NoStatus        = 1005;
    Abnormal        = 1006;
    InvalidPayload  = 1007;
    PolicyViolation = 1008;
    TooBig          = 1009;
    InternalError   = 1011;

  private const
    Reserved         = 1004;
    LastDefined      = 1014;
    FirstApplication = 3000;
    LastApplication  = 4999;

  public
    /// RFC 6455 7.4.1: 1004, 1005, 1006 and 1015 must never appear in a Close frame.
    class function IsValidOnWire(const Code: Word): Boolean; static;
  end;

  TWsLimits = record
  public const
    MaxControlPayload = 125;
    WaitForever       = -1;
  end;

  /// RFC 7692 negotiated permessage-deflate parameters.
  TWsDeflateParams = record
    IsEnabled: Boolean;
    ServerNoContextTakeover: Boolean;
    ClientNoContextTakeover: Boolean;
    ServerMaxWindowBits: Integer;
    ClientMaxWindowBits: Integer;
  end;

  /// Payload points into a queue slot and is only valid until the slot is
  /// released (Release) or the handler returns.
  TWsMessage = record
    Opcode: TWsOpcode;
    Payload: PByte;
    Len: Integer;

    function IsText: Boolean; inline;
    function AsString: string;
    function AsBytes: TBytes;
  end;

  TWsMessageProc = reference to procedure(const Msg: TWsMessage);

implementation

uses
  WebSocket4D.Utf8;

{ TWsCloseCode }

class function TWsCloseCode.IsValidOnWire(const Code: Word): Boolean;
begin
  const IsDefined = ((Code >= Normal) and (Code <= LastDefined));
  const IsReserved = ((Code = Reserved) or (Code = NoStatus) or (Code = Abnormal));
  const IsApplication = ((Code >= FirstApplication) and (Code <= LastApplication));
  Result := (IsDefined and not IsReserved) or IsApplication;
end;

{ TWsMessage }

function TWsMessage.IsText: Boolean;
begin
  Result := Opcode = TWsOpcode.Text;
end;

function TWsMessage.AsString: string;
begin
  Result := TWsUtf8.Decode(Payload, Len);
end;

function TWsMessage.AsBytes: TBytes;
begin
  SetLength(Result, Len);
  const HasPayload = (Len > 0);
  if HasPayload then
  begin
    Move(Payload^, Result[0], Len);
  end;
end;

end.
