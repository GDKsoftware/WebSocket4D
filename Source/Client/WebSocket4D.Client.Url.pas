unit WebSocket4D.Client.Url;

interface

type
  TWsUrl = record
  private
    class procedure GuardCharacters(const Url: string); static;
    class procedure GuardAuthority(const Url: string; const Authority: string); static;
    class function FindSchemeEnd(const Url: string): Integer; static;
    class function IsSecureScheme(const Scheme: string): Boolean; static;
    class function FindPathStart(const Rest: string): Integer; static;
    class function NormalizeResource(const RawResource: string): string; static;
    class function FindPortStart(const Authority: string): Integer; static;
    class function ExtractHost(const Authority: string; const PortStart: Integer): string; static;
    class function ExtractPort(const Authority: string; const PortStart: Integer; const IsSecure: Boolean): Word; static;
    class function ParsePort(const Text: string): Word; static;

  public
    IsSecure: Boolean;
    Host: string;
    Port: Word;
    Resource: string;

    class function Parse(const Url: string): TWsUrl; static;
    function HostHeader: string;
    function TryGetQueryValue(const Name: string; out Value: string): Boolean;
  end;

implementation

uses
  System.SysUtils,
  System.Math,
  WebSocket4D.Exceptions;

const
  SchemeSeparator          = '://';
  SchemePlain              = 'ws';
  SchemeSecure             = 'wss';
  SchemeHttp               = 'http';
  SchemeHttps              = 'https';
  RootResource             = '/';
  QueryStart               = '?';
  QuerySeparator           = '&';
  QueryAssignment          = '=';
  Ipv6Open                 = '[';
  Ipv6Close                = ']';
  PortSeparator            = ':';
  FragmentStart            = '#';
  UserInfoEnd              = '@';
  DeleteCharacter          = #127;
  HostWithPortFormat       = '%s:%d';
  Ipv6HostFormat           = '[%s]';
  RootedResourceFormat     = '/%s';
  InvalidUrlMessage        = 'Invalid WebSocket URL "%s"';
  InvalidPortMessage       = 'Invalid port "%s" in WebSocket URL';
  UnsupportedSchemeMessage = 'Unsupported URL scheme "%s", expected ws or wss';
  FragmentMessage          = 'Invalid WebSocket URL "%s": a fragment ("#") is not allowed, escape it as %%23';
  ControlCharMessage       = 'Invalid WebSocket URL "%s": spaces and control characters are not allowed';
  UserInfoMessage          = 'Invalid WebSocket URL "%s": user info ("user@host") is not allowed';
  DefaultPortPlain         = 80;
  DefaultPortSecure        = 443;

{ TWsUrl }

class function TWsUrl.Parse(const Url: string): TWsUrl;
begin
  GuardCharacters(Url);
  const SchemeEnd = FindSchemeEnd(Url);
  const Scheme = Url.Substring(0, SchemeEnd);
  const Rest = Url.Substring(SchemeEnd + SchemeSeparator.Length);
  const PathStart = FindPathStart(Rest);
  const Authority = Rest.Substring(0, PathStart);
  const RawResource = Rest.Substring(PathStart);
  GuardAuthority(Url, Authority);
  const PortStart = FindPortStart(Authority);

  Result.IsSecure := IsSecureScheme(Scheme);
  Result.Resource := NormalizeResource(RawResource);
  Result.Host     := ExtractHost(Authority, PortStart);
  Result.Port     := ExtractPort(Authority, PortStart, Result.IsSecure);
  if Result.Host.IsEmpty then
    raise EWebSocketError.CreateFmt(InvalidUrlMessage, [Url]);
end;

class procedure TWsUrl.GuardCharacters(const Url: string);
begin
  if Url.Contains(FragmentStart) then
    raise EWebSocketError.CreateFmt(FragmentMessage, [Url]);

  for var Character in Url do
  begin
    const IsControl = ((Character <= ' ') or (Character = DeleteCharacter));
    if IsControl then
      raise EWebSocketError.CreateFmt(ControlCharMessage, [Url]);
  end;
end;

class procedure TWsUrl.GuardAuthority(const Url: string; const Authority: string);
begin
  if Authority.Contains(UserInfoEnd) then
    raise EWebSocketError.CreateFmt(UserInfoMessage, [Url]);
end;

class function TWsUrl.FindSchemeEnd(const Url: string): Integer;
begin
  Result := Url.IndexOf(SchemeSeparator);
  const HasScheme = (Result > 0);
  if not HasScheme then
    raise EWebSocketError.CreateFmt(InvalidUrlMessage, [Url]);
end;

class function TWsUrl.IsSecureScheme(const Scheme: string): Boolean;
begin
  const LowerScheme = Scheme.ToLower;
  const IsPlain = ((LowerScheme = SchemePlain) or (LowerScheme = SchemeHttp));
  Result := ((LowerScheme = SchemeSecure) or (LowerScheme = SchemeHttps));
  if not (IsPlain or Result) then
    raise EWebSocketError.CreateFmt(UnsupportedSchemeMessage, [Scheme]);
end;

class function TWsUrl.FindPathStart(const Rest: string): Integer;
begin
  Result := Rest.IndexOfAny([RootResource, QueryStart]);
  const HasPath = (Result >= 0);
  if not HasPath then
  begin
    Result := Rest.Length;
  end;
end;

class function TWsUrl.NormalizeResource(const RawResource: string): string;
begin
  const IsQueryOnly = RawResource.StartsWith(QueryStart);
  if RawResource.IsEmpty then
  begin
    Result := RootResource;
  end
  else if IsQueryOnly then
  begin
    Result := Format(RootedResourceFormat, [RawResource]);
  end
  else
  begin
    Result := RawResource;
  end;
end;

class function TWsUrl.FindPortStart(const Authority: string): Integer;
begin
  Result := Authority.LastIndexOf(PortSeparator);
  const IsIpv6 = Authority.StartsWith(Ipv6Open);
  const BracketEnd = Authority.IndexOf(Ipv6Close);
  const IsInsideBrackets = (IsIpv6 and (Result < BracketEnd));
  if IsInsideBrackets then
  begin
    Result := -1;
  end;
end;

class function TWsUrl.ExtractHost(const Authority: string; const PortStart: Integer): string;
begin
  const HasPort = (PortStart >= 0);
  if HasPort then
  begin
    Result := Authority.Substring(0, PortStart);
  end
  else
  begin
    Result := Authority;
  end;
  Result := Result.Trim([Ipv6Open, Ipv6Close]);
end;

class function TWsUrl.ExtractPort(const Authority: string; const PortStart: Integer; const IsSecure: Boolean): Word;
begin
  const HasPort = (PortStart >= 0);
  if not HasPort then
    Exit(IfThen(IsSecure, DefaultPortSecure, DefaultPortPlain));

  const PortText = Authority.Substring(PortStart + 1);
  Result := ParsePort(PortText);
end;

class function TWsUrl.ParsePort(const Text: string): Word;
begin
  var Value: Integer;
  const IsNumber = TryStrToInt(Text, Value);
  const IsInRange = (IsNumber and (Value > 0) and (Value <= High(Word)));
  if not IsInRange then
    raise EWebSocketError.CreateFmt(InvalidPortMessage, [Text]);

  Result := Value;
end;

function TWsUrl.HostHeader: string;
begin
  const IsDefaultPort = ((IsSecure and (Port = DefaultPortSecure)) or (not IsSecure and (Port = DefaultPortPlain)));
  const NeedsBrackets = Host.Contains(PortSeparator);
  var HostPart := Host;
  if NeedsBrackets then
  begin
    HostPart := Format(Ipv6HostFormat, [Host]);
  end;

  if IsDefaultPort then
  begin
    Result := HostPart;
  end
  else
  begin
    Result := Format(HostWithPortFormat, [HostPart, Port]);
  end;
end;

function TWsUrl.TryGetQueryValue(const Name: string; out Value: string): Boolean;
begin
  Value := '';
  const QueryPosition = Resource.IndexOf(QueryStart);
  const HasQuery = (QueryPosition >= 0);
  if not HasQuery then
    Exit(False);

  const Query = Resource.Substring(QueryPosition + 1);
  const Parameters = Query.Split([QuerySeparator]);
  for var Parameter in Parameters do
  begin
    if Parameter.IsEmpty then
      Continue;

    const Pair = Parameter.Split([QueryAssignment], 2);
    const IsMatch = (Pair[0] = Name);
    if IsMatch then
    begin
      const HasValue = (Length(Pair) > 1);
      if HasValue then
      begin
        Value := Pair[1];
      end;
      Exit(True);
    end;
  end;
  Result := False;
end;

end.
