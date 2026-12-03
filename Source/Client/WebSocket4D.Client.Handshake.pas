unit WebSocket4D.Client.Handshake;

interface

uses
  System.SysUtils,
  System.Classes,
  WebSocket4D.Types,
  WebSocket4D.Client.Url,
  WebSocket4D.Client.Handshake.Types;

type
  /// RFC 6455 4.1 client opening handshake and 4.2.2 response validation;
  /// RFC 7692 5 permessage-deflate negotiation.
  TWsHandshake = class
  private type
    TResponseHeaders = record
      Upgrade: string;
      Connection: string;
      Accept: string;
      Protocol: string;
      Extensions: string;
    end;

  private
    FKey: string;
    FUrl: TWsUrl;
    FProtocols: string;
    FHeaders: TStrings;
    FIsDeflateOffered: Boolean;

    class function NewKey: string; static;
    class function ParseStatusLine(const Line: string): Integer; static;
    class function ReadHeaders(const Lines: TArray<string>): TResponseHeaders; static;
    class function Joined(const Current: string; const Value: string): string; static;
    class function HasToken(const List: string; const Token: string): Boolean; static;
    class procedure AddHeader(const Lines: TStrings; const Name: string; const Value: string); static;
    class function ParseHeaderLine(const Line: string; const NameValueSeparator: Char): TWsHeaderField; static;
    class procedure GuardFieldName(const Name: string); static;
    class procedure GuardFieldValue(const Field: TWsHeaderField); static;
    class function IsTokenChar(const Character: Char): Boolean; static;
    class function IsControlChar(const Character: Char): Boolean; static;
    class function IsManagedHeader(const Name: string): Boolean; static;
    class function SplitProtocols(const Protocols: string): TArray<string>; static;
    class procedure GuardProtocolName(const Name: string; const Position: Integer); static;
    class procedure GuardUniqueProtocols(const Names: TArray<string>); static;
    procedure AddRequestLines(const Lines: TStrings);
    procedure ValidateUpgrade(const Headers: TResponseHeaders);
    procedure ValidateProtocol(const Protocol: string);
    function NegotiateDeflate(const Extensions: string): TWsDeflateParams;

  public
    class function AcceptFor(const Key: string): string; static;
    class function FindHeadEnd(const Head: PByte; const Len: Integer): Integer; static;
    class procedure GuardHeaders(const Headers: TStrings); static;
    class procedure GuardProtocols(const Protocols: string); static;

    constructor Create(const Url: TWsUrl; const Protocols: string; const Headers: TStrings; const IsDeflateOffered: Boolean);

    function BuildRequest: TBytes;
    function ParseResponse(const Head: string): TWsHandshakeResponse;

    property Key: string read FKey;
  end;

implementation

uses
  System.Math,
  System.Hash,
  System.NetEncoding,
  WebSocket4D.Exceptions,
  WebSocket4D.Client.Handshake.Deflate;

const
  WebSocketGuid              = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
  DeflateOffer               = 'permessage-deflate; client_max_window_bits';
  HeaderHost                 = 'Host';
  HeaderUpgrade              = 'Upgrade';
  HeaderConnection           = 'Connection';
  HeaderKey                  = 'Sec-WebSocket-Key';
  HeaderVersion              = 'Sec-WebSocket-Version';
  HeaderAccept               = 'Sec-WebSocket-Accept';
  HeaderProtocol             = 'Sec-WebSocket-Protocol';
  HeaderExtensions           = 'Sec-WebSocket-Extensions';
  UpgradeToken               = 'websocket';
  WebSocketVersion           = '13';
  HeaderSeparator            = ':';
  ListSeparator              = ',';
  StatusSeparator            = ' ';
  CrLf                       = #13#10;
  HttpPrefix                 = 'HTTP/';
  RequestLineFormat          = 'GET %s HTTP/1.1';
  HeaderLineFormat           = '%s: %s';
  ListJoinFormat             = '%s, %s';
  BadStatusMessage           = 'Handshake failed: server returned HTTP %d';
  BadStatusLineMessage       = 'Handshake failed: malformed status line "%s"';
  MissingUpgradeMessage      = 'Handshake failed: missing or invalid Upgrade/Connection header';
  BadAcceptMessage           = 'Handshake failed: Sec-WebSocket-Accept mismatch';
  UnexpectedExtensionMessage = 'Handshake failed: server selected extension "%s" that was not offered';
  UnexpectedProtocolMessage  = 'Handshake failed: server selected subprotocol "%s" that was not offered';
  HttpStatusSwitching        = 101;
  HeaderNameMissingMessage   = 'Header line "%s" has no name; use "Name: value" or "Name=value"';
  HeaderLineBreakMessage     = 'Header "%s" contains CR or LF';
  HeaderNameInvalidMessage   = 'Header name "%s" contains a character that is not allowed in an HTTP field name';
  HeaderValueInvalidMessage  = 'Header "%s" contains a control character in its value';
  HeaderManagedMessage       = 'Header "%s" is sent by the client itself and cannot be added';
  ProtocolEmptyMessage       = 'Protocols entry %d is empty; separate subprotocol names with a comma';
  ProtocolInvalidMessage     = 'Protocols entry %d contains character #%d, which is not allowed in a subprotocol name';
  ProtocolDuplicateMessage   = 'Protocols lists subprotocol "%s" more than once';
  TokenSymbols               = '!#$%&''*+-.^_`|~';
  Cr                         = #13;
  Lf                         = #10;
  Tab                        = #9;
  Space                      = ' ';
  DeleteChar                 = #127;
  ManagedHeaders: array[0..6] of string = (HeaderHost, HeaderUpgrade, HeaderConnection, HeaderKey,
                                           HeaderVersion, HeaderProtocol, HeaderExtensions);

{ TWsHandshake }

class function TWsHandshake.AcceptFor(const Key: string): string;
begin
  const Combined = Format('%s%s', [Key, WebSocketGuid]);
  const Digest = THashSHA1.GetHashBytes(Combined);
  Result := TNetEncoding.Base64.EncodeBytesToString(Digest);
end;

class function TWsHandshake.FindHeadEnd(const Head: PByte; const Len: Integer): Integer;
begin
  for var Position := 3 to Len - 1 do
  begin
    const IsTerminator = ((Head[Position] = 10) and (Head[Position - 1] = 13) and
                          (Head[Position - 2] = 10) and (Head[Position - 3] = 13));
    if IsTerminator then
      Exit(Position + 1);
  end;
  Result := 0;
end;

class procedure TWsHandshake.GuardHeaders(const Headers: TStrings);
begin
  for var Line in Headers do
  begin
    ParseHeaderLine(Line, Headers.NameValueSeparator);
  end;
end;

class function TWsHandshake.ParseHeaderLine(const Line: string; const NameValueSeparator: Char): TWsHeaderField;
begin
  const Separator = Line.IndexOfAny([HeaderSeparator, NameValueSeparator]);
  const HasSeparator = (Separator >= 0);
  if not HasSeparator then
    raise EWebSocketError.CreateFmt(HeaderNameMissingMessage, [Line]);

  const RawName = Line.Substring(0, Separator);
  const RawValue = Line.Substring(Separator + 1);
  Result.Name  := RawName.Trim;
  Result.Value := RawValue.Trim;
  if Result.Name.IsEmpty then
    raise EWebSocketError.CreateFmt(HeaderNameMissingMessage, [Line]);

  const HasLineBreak = (Line.IndexOfAny([Cr, Lf]) >= 0);
  if HasLineBreak then
    raise EWebSocketError.CreateFmt(HeaderLineBreakMessage, [Result.Name]);

  GuardFieldName(Result.Name);
  GuardFieldValue(Result);
end;

class procedure TWsHandshake.GuardFieldName(const Name: string);
begin
  for var Character in Name do
  begin
    const IsAllowed = IsTokenChar(Character);
    if not IsAllowed then
      raise EWebSocketError.CreateFmt(HeaderNameInvalidMessage, [Name]);
  end;

  const IsManaged = IsManagedHeader(Name);
  if IsManaged then
    raise EWebSocketError.CreateFmt(HeaderManagedMessage, [Name]);
end;

class procedure TWsHandshake.GuardFieldValue(const Field: TWsHeaderField);
begin
  for var Character in Field.Value do
  begin
    const IsControl = IsControlChar(Character);
    if IsControl then
      raise EWebSocketError.CreateFmt(HeaderValueInvalidMessage, [Field.Name]);
  end;
end;

class function TWsHandshake.IsTokenChar(const Character: Char): Boolean;
begin
  const IsAlphaNumeric = CharInSet(Character, ['0'..'9', 'A'..'Z', 'a'..'z']);
  const IsSymbol = (TokenSymbols.IndexOf(Character) >= 0);
  Result := (IsAlphaNumeric or IsSymbol);
end;

class function TWsHandshake.IsControlChar(const Character: Char): Boolean;
begin
  const IsBelowSpace = (Character < Space);
  const IsTab = (Character = Tab);
  const IsDelete = (Character = DeleteChar);
  Result := ((IsBelowSpace and not IsTab) or IsDelete);
end;

class function TWsHandshake.IsManagedHeader(const Name: string): Boolean;
begin
  for var Managed in ManagedHeaders do
  begin
    const IsMatch = SameText(Name, Managed);
    if IsMatch then
      Exit(True);
  end;
  Result := False;
end;

class procedure TWsHandshake.GuardProtocols(const Protocols: string);
begin
  if Protocols.IsEmpty then
    Exit;

  const Names = SplitProtocols(Protocols);
  for var Index := 0 to High(Names) do
  begin
    const Position = Index + 1;
    GuardProtocolName(Names[Index], Position);
  end;
  GuardUniqueProtocols(Names);
end;

class function TWsHandshake.SplitProtocols(const Protocols: string): TArray<string>;
begin
  const Names = Protocols.Split([ListSeparator]);
  SetLength(Result, Length(Names));
  for var Index := 0 to High(Names) do
  begin
    Result[Index] := Names[Index].Trim([Space, Tab]);
  end;
end;

class procedure TWsHandshake.GuardProtocolName(const Name: string; const Position: Integer);
begin
  if Name.IsEmpty then
    raise EWebSocketError.CreateFmt(ProtocolEmptyMessage, [Position]);

  for var Character in Name do
  begin
    const IsAllowed = IsTokenChar(Character);
    if not IsAllowed then
      raise EWebSocketError.CreateFmt(ProtocolInvalidMessage, [Position, Ord(Character)]);
  end;
end;

class procedure TWsHandshake.GuardUniqueProtocols(const Names: TArray<string>);
begin
  for var Index := 1 to High(Names) do
  begin
    for var Earlier := 0 to Index - 1 do
    begin
      const IsDuplicate = (Names[Index] = Names[Earlier]);
      if IsDuplicate then
        raise EWebSocketError.CreateFmt(ProtocolDuplicateMessage, [Names[Index]]);
    end;
  end;
end;

class function TWsHandshake.NewKey: string;
begin
  const Nonce = TGUID.NewGuid;
  const NonceBytes = Nonce.ToByteArray;
  Result := TNetEncoding.Base64.EncodeBytesToString(NonceBytes);
end;

class procedure TWsHandshake.AddHeader(const Lines: TStrings; const Name: string; const Value: string);
begin
  const Line = Format(HeaderLineFormat, [Name, Value]);
  Lines.Add(Line);
end;

class function TWsHandshake.ParseStatusLine(const Line: string): Integer;
begin
  const Parts = Line.Split([StatusSeparator], TStringSplitOptions.ExcludeEmpty);
  const IsHttp = ((Length(Parts) >= 2) and Parts[0].StartsWith(HttpPrefix));
  if not IsHttp then
    raise EWebSocketHandshakeError.CreateFmt(BadStatusLineMessage, [Line]);

  Result := StrToIntDef(Parts[1], 0);
end;

class function TWsHandshake.ReadHeaders(const Lines: TArray<string>): TResponseHeaders;
begin
  Result := Default(TResponseHeaders);
  for var Index := 1 to High(Lines) do
  begin
    const Line = Lines[Index];
    const Separator = Line.IndexOf(HeaderSeparator);
    const HasSeparator = (Separator > 0);
    if not HasSeparator then
      Continue;

    const RawName = Line.Substring(0, Separator);
    const RawValue = Line.Substring(Separator + 1);
    const Name = RawName.Trim;
    const Value = RawValue.Trim;
    if SameText(Name, HeaderUpgrade) then
    begin
      Result.Upgrade := Joined(Result.Upgrade, Value);
    end
    else if SameText(Name, HeaderConnection) then
    begin
      Result.Connection := Joined(Result.Connection, Value);
    end
    else if SameText(Name, HeaderAccept) then
    begin
      Result.Accept := Joined(Result.Accept, Value);
    end
    else if SameText(Name, HeaderProtocol) then
    begin
      Result.Protocol := Joined(Result.Protocol, Value);
    end
    else if SameText(Name, HeaderExtensions) then
    begin
      Result.Extensions := Joined(Result.Extensions, Value);
    end;
  end;
end;

class function TWsHandshake.Joined(const Current: string; const Value: string): string;
begin
  if Current.IsEmpty then
  begin
    Result := Value;
  end
  else
  begin
    Result := Format(ListJoinFormat, [Current, Value]);
  end;
end;

class function TWsHandshake.HasToken(const List: string; const Token: string): Boolean;
begin
  const Items = List.Split([ListSeparator]);
  for var Item in Items do
  begin
    const Trimmed = Item.Trim;
    if SameText(Trimmed, Token) then
      Exit(True);
  end;
  Result := False;
end;

constructor TWsHandshake.Create(const Url: TWsUrl; const Protocols: string; const Headers: TStrings; const IsDeflateOffered: Boolean);
begin
  inherited Create;
  FKey              := NewKey;
  FUrl              := Url;
  FProtocols        := Protocols;
  FHeaders          := Headers;
  FIsDeflateOffered := IsDeflateOffered;
end;

function TWsHandshake.BuildRequest: TBytes;
begin
  const Lines = TStringList.Create;
  try
    Lines.LineBreak := CrLf;
    AddRequestLines(Lines);
    const Request = Format('%s%s', [Lines.Text, CrLf]);
    Result := TEncoding.UTF8.GetBytes(Request);
  finally
    Lines.Free;
  end;
end;

procedure TWsHandshake.AddRequestLines(const Lines: TStrings);
begin
  const RequestLine = Format(RequestLineFormat, [FUrl.Resource]);
  const HostHeader = FUrl.HostHeader;
  Lines.Add(RequestLine);
  AddHeader(Lines, HeaderHost, HostHeader);
  AddHeader(Lines, HeaderUpgrade, UpgradeToken);
  AddHeader(Lines, HeaderConnection, HeaderUpgrade);
  AddHeader(Lines, HeaderKey, FKey);
  AddHeader(Lines, HeaderVersion, WebSocketVersion);
  GuardProtocols(FProtocols);
  if not FProtocols.IsEmpty then
  begin
    AddHeader(Lines, HeaderProtocol, FProtocols);
  end;
  if FIsDeflateOffered then
  begin
    AddHeader(Lines, HeaderExtensions, DeflateOffer);
  end;
  if Assigned(FHeaders) then
  begin
    for var Line in FHeaders do
    begin
      const Field = ParseHeaderLine(Line, FHeaders.NameValueSeparator);
      AddHeader(Lines, Field.Name, Field.Value);
    end;
  end;
end;

function TWsHandshake.ParseResponse(const Head: string): TWsHandshakeResponse;
begin
  const Lines = Head.Split([CrLf], TStringSplitOptions.ExcludeEmpty);
  const HasStatusLine = (Length(Lines) > 0);
  if not HasStatusLine then
    raise EWebSocketHandshakeError.CreateFmt(BadStatusLineMessage, ['']);

  Result.StatusCode := ParseStatusLine(Lines[0]);
  const IsSwitching = (Result.StatusCode = HttpStatusSwitching);
  if not IsSwitching then
    raise EWebSocketHandshakeError.CreateFmt(BadStatusMessage, [Result.StatusCode]);

  const Headers = ReadHeaders(Lines);
  ValidateUpgrade(Headers);
  ValidateProtocol(Headers.Protocol);
  Result.Protocol := Headers.Protocol;
  Result.Deflate  := NegotiateDeflate(Headers.Extensions);
end;

procedure TWsHandshake.ValidateUpgrade(const Headers: TResponseHeaders);
begin
  const IsUpgrade = SameText(Headers.Upgrade, UpgradeToken);
  const IsConnectionUpgrade = HasToken(Headers.Connection, HeaderUpgrade);
  if not (IsUpgrade and IsConnectionUpgrade) then
    raise EWebSocketHandshakeError.Create(MissingUpgradeMessage);

  const ExpectedAccept = AcceptFor(FKey);
  const IsAccepted = (Headers.Accept = ExpectedAccept);
  if not IsAccepted then
    raise EWebSocketHandshakeError.Create(BadAcceptMessage);
end;

procedure TWsHandshake.ValidateProtocol(const Protocol: string);
begin
  if Protocol.IsEmpty then
    Exit;

  const Offered = SplitProtocols(FProtocols);
  for var Name in Offered do
  begin
    const IsOffered = (Name = Protocol);
    if IsOffered then
      Exit;
  end;
  raise EWebSocketHandshakeError.CreateFmt(UnexpectedProtocolMessage, [Protocol]);
end;

function TWsHandshake.NegotiateDeflate(const Extensions: string): TWsDeflateParams;
begin
  Result := Default(TWsDeflateParams);
  if Extensions.IsEmpty then
    Exit;

  Result := TWsDeflateResponse.Parse(Extensions);
  if not FIsDeflateOffered then
    raise EWebSocketHandshakeError.CreateFmt(UnexpectedExtensionMessage, [Extensions]);
end;

end.
