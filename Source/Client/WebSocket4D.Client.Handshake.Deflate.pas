unit WebSocket4D.Client.Handshake.Deflate;

{$SCOPEDENUMS ON}

interface

uses
  WebSocket4D.Types;

type
  /// RFC 7692 7: the client MUST fail the connection when the server's
  /// permessage-deflate response holds anything but one permessage-deflate
  /// element, an unknown or repeated parameter, or an invalid value.
  TWsDeflateResponse = class
  private type
    TParam = (ServerNoTakeover, ClientNoTakeover, ServerMaxWindowBits, ClientMaxWindowBits);
    TParams = set of TParam;

  private const
    MinWindowBits = 8;
    MaxWindowBits = 15;

  private
    FParams: TWsDeflateParams;
    FSeen: TParams;

    class function ParamFor(const Name: string): TParam; static;
    class function WindowBitsFor(const Name: string; const Value: string): Integer; static;
    procedure ApplyParam(const Text: string);
    procedure MarkSeen(const Param: TParam; const Name: string);

  public
    class function Parse(const Value: string): TWsDeflateParams; static;
  end;

implementation

uses
  System.SysUtils,
  WebSocket4D.Exceptions;

const
  PerMessageDeflate       = 'permessage-deflate';
  ServerNoTakeoverName    = 'server_no_context_takeover';
  ClientNoTakeoverName    = 'client_no_context_takeover';
  ServerMaxBitsName       = 'server_max_window_bits';
  ClientMaxBitsName       = 'client_max_window_bits';
  ListSeparator           = ',';
  ParamSeparator          = ';';
  ValueSeparator          = '=';
  Quote                   = '"';
  DefaultWindowBits       = 15;
  UnsupportedClientBits   = 8;
  MultipleMessage         = 'Handshake failed: server selected more than one extension: "%s"';
  UnexpectedMessage       = 'Handshake failed: server selected extension "%s" that was not offered';
  UnknownParamMessage     = 'Handshake failed: unknown permessage-deflate parameter "%s"';
  DuplicateParamMessage   = 'Handshake failed: permessage-deflate parameter "%s" appears more than once';
  InvalidValueMessage     = 'Handshake failed: invalid value for permessage-deflate parameter "%s"';
  UnsupportedBitsMessage  = 'Handshake failed: client_max_window_bits=8 is not supported (zlib needs at least 9)';

{ TWsDeflateResponse }

class function TWsDeflateResponse.Parse(const Value: string): TWsDeflateParams;
begin
  const Extensions = Value.Split([ListSeparator]);
  const IsSingle = (Length(Extensions) = 1);
  if not IsSingle then
    raise EWebSocketHandshakeError.CreateFmt(MultipleMessage, [Value]);

  const Params = Extensions[0].Split([ParamSeparator]);
  const Name = Params[0].Trim;
  if not SameText(Name, PerMessageDeflate) then
    raise EWebSocketHandshakeError.CreateFmt(UnexpectedMessage, [Name]);

  const Response = TWsDeflateResponse.Create;
  try
    Response.FParams.IsEnabled           := True;
    Response.FParams.ServerMaxWindowBits := DefaultWindowBits;
    Response.FParams.ClientMaxWindowBits := DefaultWindowBits;
    for var Index := 1 to High(Params) do
    begin
      Response.ApplyParam(Params[Index]);
    end;
    Result := Response.FParams;
  finally
    Response.Free;
  end;
end;

class function TWsDeflateResponse.ParamFor(const Name: string): TParam;
begin
  if SameText(Name, ServerNoTakeoverName) then
  begin
    Result := TParam.ServerNoTakeover;
  end
  else if SameText(Name, ClientNoTakeoverName) then
  begin
    Result := TParam.ClientNoTakeover;
  end
  else if SameText(Name, ServerMaxBitsName) then
  begin
    Result := TParam.ServerMaxWindowBits;
  end
  else if SameText(Name, ClientMaxBitsName) then
  begin
    Result := TParam.ClientMaxWindowBits;
  end
  else
  begin
    raise EWebSocketHandshakeError.CreateFmt(UnknownParamMessage, [Name]);
  end;
end;

class function TWsDeflateResponse.WindowBitsFor(const Name: string; const Value: string): Integer;
begin
  var Bits := 0;
  const IsNumber = TryStrToInt(Value, Bits);
  const IsCanonical = (IsNumber and (IntToStr(Bits) = Value));
  const IsInRange = ((Bits >= MinWindowBits) and (Bits <= MaxWindowBits));
  if not (IsCanonical and IsInRange) then
    raise EWebSocketHandshakeError.CreateFmt(InvalidValueMessage, [Name]);
  Result := Bits;
end;

procedure TWsDeflateResponse.ApplyParam(const Text: string);
begin
  const Param = Text.Trim;
  const Separator = Param.IndexOf(ValueSeparator);
  const HasValue = (Separator >= 0);
  var Name := Param;
  var Value := '';
  if HasValue then
  begin
    const RawName = Param.Substring(0, Separator);
    const RawValue = Param.Substring(Separator + 1);
    const TrimmedValue = RawValue.Trim;
    Name  := RawName.Trim;
    Value := TrimmedValue.DeQuotedString(Quote);
  end;

  const Kind = ParamFor(Name);
  MarkSeen(Kind, Name);
  case Kind of
    TParam.ServerNoTakeover:
      begin
        if HasValue then
          raise EWebSocketHandshakeError.CreateFmt(InvalidValueMessage, [Name]);
        FParams.ServerNoContextTakeover := True;
      end;
    TParam.ClientNoTakeover:
      begin
        if HasValue then
          raise EWebSocketHandshakeError.CreateFmt(InvalidValueMessage, [Name]);
        FParams.ClientNoContextTakeover := True;
      end;
    TParam.ServerMaxWindowBits:
      begin
        FParams.ServerMaxWindowBits := WindowBitsFor(Name, Value);
      end;
    TParam.ClientMaxWindowBits:
      begin
        const Bits = WindowBitsFor(Name, Value);
        const IsUnsupported = (Bits = UnsupportedClientBits);
        if IsUnsupported then
          raise EWebSocketHandshakeError.Create(UnsupportedBitsMessage);
        FParams.ClientMaxWindowBits := Bits;
      end;
  else
    raise EWebSocketHandshakeError.CreateFmt(UnknownParamMessage, [Name]);
  end;
end;

procedure TWsDeflateResponse.MarkSeen(const Param: TParam; const Name: string);
begin
  const IsRepeated = (Param in FSeen);
  if IsRepeated then
    raise EWebSocketHandshakeError.CreateFmt(DuplicateParamMessage, [Name]);
  Include(FSeen, Param);
end;

end.
