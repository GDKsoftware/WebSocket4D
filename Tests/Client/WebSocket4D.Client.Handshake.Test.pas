unit WebSocket4D.Client.Handshake.Test;

interface

uses
  DUnitX.TestFramework,
  WebSocket4D.Client.Handshake.Types,
  WebSocket4D.Client.Handshake;

type
  [TestFixture]
  TWsHandshakeTests = class
  private
    function CreateHandshake(const Protocols: string; const IsDeflateOffered: Boolean): TWsHandshake;
    class function ResponseHead(const Accept: string; const ExtraHeader: string): string; static;
    function ParseWithConnection(const Connection: string): TWsHandshakeResponse;
    function BuildRequestWithHeader(const HeaderLine: string): string;
    function BuildRequestWithProtocols(const Protocols: string): string;

  public
    [Test]
    procedure AcceptFor_Rfc6455Example_ReturnsExpectedKey;

    [Test]
    procedure BuildRequest_WithDeflate_ContainsRequiredHeaders;

    [Test]
    procedure ParseResponse_Deflate_ReadsParameters;

    [Test]
    procedure ParseResponse_DeflateNotOffered_RaisesHandshakeError;

    [Test]
    [TestCase('NothingOffered', '', ';')]
    [TestCase('OfferedInOtherCase', 'superchat, Chat', ';')]
    procedure ParseResponse_ProtocolNotOffered_RaisesHandshakeError(const Offered: string);

    [Test]
    procedure ParseResponse_OfferedProtocol_ReturnsProtocol;

    [Test]
    procedure ParseResponse_WrongAccept_RaisesHandshakeError;

    [Test]
    procedure ParseResponse_Status200_RaisesHandshakeError;

    [Test]
    [TestCase('TokenList', 'keep-alive, Upgrade', '|')]
    [TestCase('LowerCase', 'upgrade')]
    procedure ParseResponse_ConnectionWithUpgradeToken_Succeeds(const Connection: string);

    [Test]
    [TestCase('NoUpgrade', 'no-upgrade')]
    [TestCase('KeepAliveOnly', 'keep-alive')]
    procedure ParseResponse_ConnectionWithoutUpgradeToken_RaisesHandshakeError(const Connection: string);

    [Test]
    [TestCase('ColonAndSpace', 'X-Raw: one line|X-Raw: one line', '|')]
    [TestCase('ColonOnly', 'X-Raw:one line|X-Raw: one line', '|')]
    [TestCase('EqualsSign', 'X-Raw=one line|X-Raw: one line', '|')]
    [TestCase('ColonValueWithEquals', 'Cookie: a=b|Cookie: a=b', '|')]
    [TestCase('EqualsValueWithColon', 'Authorization=Basic a:b|Authorization: Basic a:b', '|')]
    [TestCase('TokenSymbolsInName', 'X-A!#$%&''*+.^_`~1: v|X-A!#$%&''*+.^_`~1: v', '|')]
    [TestCase('TabInValue', 'X-Raw: a'#9'b|X-Raw: a'#9'b', '|')]
    [TestCase('NonAsciiValue', 'X-Name: Zo'#$00EB'|X-Name: Zo'#$00EB, '|')]
    procedure BuildRequest_CustomHeader_SendsNameAndValue(const HeaderLine: string; const ExpectedLine: string);

    [Test]
    [TestCase('Empty', '')]
    [TestCase('NoSeparator', 'X-Raw')]
    [TestCase('ColonWithoutName', ': value')]
    [TestCase('EqualsWithoutName', '=value')]
    [TestCase('CrLfInValue', 'X-Raw: a'#13#10'Injected: b')]
    [TestCase('LfInValue', 'X-Raw=a'#10'b')]
    [TestCase('CrInName', 'X'#13'Raw: a')]
    [TestCase('TrailingCrLf', 'X-Raw: a'#13#10)]
    [TestCase('SpaceInName', 'My Header: x')]
    [TestCase('TabInName', 'X-Tab'#9'Name: x')]
    [TestCase('SeparatorInName', 'X(Raw): x')]
    [TestCase('NonAsciiInName', 'X-Zo'#$00EB': x')]
    [TestCase('ControlInValue', 'X-Raw: a'#1'b')]
    [TestCase('DeleteInValue', 'X-Raw: a'#127'b')]
    procedure BuildRequest_MalformedHeader_RaisesError(const HeaderLine: string);

    [Test]
    procedure BuildRequest_NulInValue_RaisesError;

    [Test]
    [TestCase('Host', 'Host: example.org')]
    [TestCase('Upgrade', 'Upgrade: h2c')]
    [TestCase('Connection', 'Connection=close')]
    [TestCase('Key', 'sec-websocket-key: abc')]
    [TestCase('Version', 'Sec-WebSocket-Version: 8')]
    [TestCase('Protocol', 'Sec-WebSocket-Protocol: chat')]
    [TestCase('Extensions', 'SEC-WEBSOCKET-EXTENSIONS: x')]
    procedure BuildRequest_ManagedHeader_RaisesError(const HeaderLine: string);

    [Test]
    [TestCase('Single', 'chat', ';')]
    [TestCase('CommaAndSpace', 'superchat, chat', ';')]
    [TestCase('CommaOnly', 'superchat,chat', ';')]
    [TestCase('TabsAroundComma', 'superchat'#9','#9'chat', ';')]
    [TestCase('TokenSymbols', 'v2.json+x!#$%&''*-^_`|~', ';')]
    [TestCase('SameNameInOtherCase', 'chat, Chat', ';')]
    procedure BuildRequest_ValidProtocols_SendsProtocolLine(const Protocols: string);

    [Test]
    [TestCase('CrInName', 'chat'#13'x', '|')]
    [TestCase('LfInName', 'chat'#10'x', '|')]
    [TestCase('CrLfInjection', 'chat'#13#10'Injected: b', '|')]
    [TestCase('TrailingCrLf', 'chat'#13#10, '|')]
    [TestCase('SpaceInName', 'chat room', '|')]
    [TestCase('WhitespaceOnly', '  ', '|')]
    [TestCase('EmptyBetweenCommas', 'superchat,,chat', '|')]
    [TestCase('LeadingComma', ',chat', '|')]
    [TestCase('TrailingComma', 'chat,', '|')]
    [TestCase('Semicolon', 'chat;v=1', '|')]
    [TestCase('Quoted', '"chat"', '|')]
    [TestCase('Slash', 'chat/v1', '|')]
    [TestCase('NonAscii', 'chat'#$00EB, '|')]
    [TestCase('Duplicate', 'chat, superchat, chat', '|')]
    procedure BuildRequest_MalformedProtocols_RaisesError(const Protocols: string);

    [Test]
    procedure BuildRequest_NulInProtocols_RaisesError;

    [Test]
    procedure GuardProtocols_LineBreak_NamesEntryAndCharacter;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  WebSocket4D.Exceptions,
  WebSocket4D.Client.Url;

const
  TestUrl           = 'wss://example.com/chat?x=1';
  Rfc6455Key        = 'dGhlIHNhbXBsZSBub25jZQ==';
  Rfc6455Accept     = 's3pPLMBiTxaQ9kYGzzhZRbK+xOo=';
  DeflateResponse   = 'Sec-WebSocket-Extensions: permessage-deflate; server_no_context_takeover; client_max_window_bits=10';
  ProtocolResponse  = 'Sec-WebSocket-Protocol: chat';
  OfferedProtocols  = 'superchat, chat';
  ChatProtocol      = 'chat';
  BogusAccept       = 'bogus=';
  Status200Head     = 'HTTP/1.1 200 OK'#13#10'Content-Length: 0';
  ResponseFormat    = 'HTTP/1.1 101 Switching Protocols'#13#10 +
                      'Upgrade: websocket'#13#10 +
                      'Connection: Upgrade'#13#10 +
                      'Sec-WebSocket-Accept: %s'#13#10 +
                      '%s';
  ConnectionFormat  = 'HTTP/1.1 101 Switching Protocols'#13#10 +
                      'Upgrade: websocket'#13#10 +
                      'Connection: %s'#13#10 +
                      'Sec-WebSocket-Accept: %s'#13#10;
  RequestLine       = 'GET /chat?x=1 HTTP/1.1';
  HostLine          = 'Host: example.com';
  VersionLine       = 'Sec-WebSocket-Version: 13';
  DeflateOfferLine  = 'Sec-WebSocket-Extensions: permessage-deflate; client_max_window_bits';
  RequestTerminator = #13#10#13#10;
  CrLf              = #13#10;
  NulInValue        = 'X-Raw: a'#0'b';
  ManagedFormat     = 'Header "%s" is sent by the client itself and cannot be added';
  ProtocolLine      = 'Sec-WebSocket-Protocol: %s';
  NulInProtocols    = 'chat'#0'x';
  InjectedProtocols = 'superchat, chat'#13#10'Injected: b';
  LineBreakError    = 'Protocols entry 2 contains character #13, which is not allowed in a subprotocol name';

function TWsHandshakeTests.CreateHandshake(const Protocols: string; const IsDeflateOffered: Boolean): TWsHandshake;
begin
  const Url = TWsUrl.Parse(TestUrl);
  Result := TWsHandshake.Create(Url, Protocols, nil, IsDeflateOffered);
end;

class function TWsHandshakeTests.ResponseHead(const Accept: string; const ExtraHeader: string): string;
begin
  Result := Format(ResponseFormat, [Accept, ExtraHeader]);
end;

function TWsHandshakeTests.ParseWithConnection(const Connection: string): TWsHandshakeResponse;
begin
  const Handshake = CreateHandshake('', False);
  try
    const Accept = TWsHandshake.AcceptFor(Handshake.Key);
    const Head = Format(ConnectionFormat, [Connection, Accept]);
    Result := Handshake.ParseResponse(Head);
  finally
    Handshake.Free;
  end;
end;

function TWsHandshakeTests.BuildRequestWithHeader(const HeaderLine: string): string;
begin
  const Url = TWsUrl.Parse(TestUrl);
  const Headers = TStringList.Create;
  try
    Headers.Add(HeaderLine);
    const Handshake = TWsHandshake.Create(Url, '', Headers, False);
    try
      const Request = Handshake.BuildRequest;
      Result := TEncoding.UTF8.GetString(Request);
    finally
      Handshake.Free;
    end;
  finally
    Headers.Free;
  end;
end;

function TWsHandshakeTests.BuildRequestWithProtocols(const Protocols: string): string;
begin
  const Handshake = CreateHandshake(Protocols, False);
  try
    const Request = Handshake.BuildRequest;
    Result := TEncoding.UTF8.GetString(Request);
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.AcceptFor_Rfc6455Example_ReturnsExpectedKey;
begin
  const Actual = TWsHandshake.AcceptFor(Rfc6455Key);

  Assert.AreEqual(Rfc6455Accept, Actual);
end;

procedure TWsHandshakeTests.BuildRequest_WithDeflate_ContainsRequiredHeaders;
begin
  const Handshake = CreateHandshake('', True);
  try
    const Request = Handshake.BuildRequest;
    const Text = TEncoding.ASCII.GetString(Request);

    Assert.IsTrue(Text.StartsWith(RequestLine));
    Assert.Contains(Text, HostLine);
    Assert.Contains(Text, VersionLine);
    Assert.Contains(Text, DeflateOfferLine);
    Assert.IsTrue(Text.EndsWith(RequestTerminator));
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.ParseResponse_Deflate_ReadsParameters;
begin
  const Handshake = CreateHandshake('', True);
  try
    const Accept = TWsHandshake.AcceptFor(Handshake.Key);
    const Head = ResponseHead(Accept, DeflateResponse);

    const Response = Handshake.ParseResponse(Head);

    Assert.IsTrue(Response.Deflate.IsEnabled);
    Assert.IsTrue(Response.Deflate.ServerNoContextTakeover);
    Assert.IsFalse(Response.Deflate.ClientNoContextTakeover);
    Assert.AreEqual(10, Response.Deflate.ClientMaxWindowBits);
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.ParseResponse_DeflateNotOffered_RaisesHandshakeError;
begin
  const Handshake = CreateHandshake('', False);
  try
    const Accept = TWsHandshake.AcceptFor(Handshake.Key);
    const Head = ResponseHead(Accept, DeflateResponse);

    Assert.WillRaise(
      procedure
      begin
        Handshake.ParseResponse(Head);
      end,
      EWebSocketHandshakeError);
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.ParseResponse_ProtocolNotOffered_RaisesHandshakeError(const Offered: string);
begin
  const Handshake = CreateHandshake(Offered, False);
  try
    const Accept = TWsHandshake.AcceptFor(Handshake.Key);
    const Head = ResponseHead(Accept, ProtocolResponse);

    Assert.WillRaise(
      procedure
      begin
        Handshake.ParseResponse(Head);
      end,
      EWebSocketHandshakeError);
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.ParseResponse_OfferedProtocol_ReturnsProtocol;
begin
  const Handshake = CreateHandshake(OfferedProtocols, False);
  try
    const Accept = TWsHandshake.AcceptFor(Handshake.Key);
    const Head = ResponseHead(Accept, ProtocolResponse);

    const Response = Handshake.ParseResponse(Head);

    Assert.AreEqual(ChatProtocol, Response.Protocol);
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.ParseResponse_WrongAccept_RaisesHandshakeError;
begin
  const Handshake = CreateHandshake('', True);
  try
    const Head = ResponseHead(BogusAccept, DeflateResponse);

    Assert.WillRaise(
      procedure
      begin
        Handshake.ParseResponse(Head);
      end,
      EWebSocketHandshakeError);
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.ParseResponse_Status200_RaisesHandshakeError;
begin
  const Handshake = CreateHandshake('', False);
  try
    Assert.WillRaise(
      procedure
      begin
        Handshake.ParseResponse(Status200Head);
      end,
      EWebSocketHandshakeError);
  finally
    Handshake.Free;
  end;
end;

procedure TWsHandshakeTests.ParseResponse_ConnectionWithUpgradeToken_Succeeds(const Connection: string);
begin
  Assert.WillNotRaise(
    procedure
    begin
      ParseWithConnection(Connection);
    end);
end;

procedure TWsHandshakeTests.ParseResponse_ConnectionWithoutUpgradeToken_RaisesHandshakeError(const Connection: string);
begin
  Assert.WillRaise(
    procedure
    begin
      ParseWithConnection(Connection);
    end,
    EWebSocketHandshakeError);
end;

procedure TWsHandshakeTests.BuildRequest_CustomHeader_SendsNameAndValue(const HeaderLine: string; const ExpectedLine: string);
begin
  const Expected = Format('%s%s%s', [CrLf, ExpectedLine, CrLf]);

  const Request = BuildRequestWithHeader(HeaderLine);

  Assert.Contains(Request, Expected);
end;

procedure TWsHandshakeTests.BuildRequest_MalformedHeader_RaisesError(const HeaderLine: string);
begin
  Assert.WillRaise(
    procedure
    begin
      BuildRequestWithHeader(HeaderLine);
    end,
    EWebSocketError);
end;

procedure TWsHandshakeTests.BuildRequest_NulInValue_RaisesError;
begin
  Assert.WillRaise(
    procedure
    begin
      BuildRequestWithHeader(NulInValue);
    end,
    EWebSocketError);
end;

procedure TWsHandshakeTests.BuildRequest_ManagedHeader_RaisesError(const HeaderLine: string);
begin
  const Separator = HeaderLine.IndexOfAny([':', '=']);
  const Name = HeaderLine.Substring(0, Separator);
  const Expected = Format(ManagedFormat, [Name]);

  Assert.WillRaiseWithMessage(
    procedure
    begin
      BuildRequestWithHeader(HeaderLine);
    end,
    EWebSocketError,
    Expected);
end;

procedure TWsHandshakeTests.BuildRequest_ValidProtocols_SendsProtocolLine(const Protocols: string);
begin
  const Line = Format(ProtocolLine, [Protocols]);
  const Expected = Format('%s%s%s', [CrLf, Line, CrLf]);

  const Request = BuildRequestWithProtocols(Protocols);

  Assert.Contains(Request, Expected);
end;

procedure TWsHandshakeTests.BuildRequest_MalformedProtocols_RaisesError(const Protocols: string);
begin
  Assert.WillRaise(
    procedure
    begin
      BuildRequestWithProtocols(Protocols);
    end,
    EWebSocketError);
end;

procedure TWsHandshakeTests.BuildRequest_NulInProtocols_RaisesError;
begin
  Assert.WillRaise(
    procedure
    begin
      BuildRequestWithProtocols(NulInProtocols);
    end,
    EWebSocketError);
end;

procedure TWsHandshakeTests.GuardProtocols_LineBreak_NamesEntryAndCharacter;
begin
  Assert.WillRaiseWithMessage(
    procedure
    begin
      TWsHandshake.GuardProtocols(InjectedProtocols);
    end,
    EWebSocketError,
    LineBreakError);
end;

end.
