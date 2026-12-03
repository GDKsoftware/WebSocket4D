unit WebSocket4D.Client.Handshake.Deflate.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsDeflateResponseTests = class
  public
    [Test]
    procedure Parse_AllParameters_ReadsValues;

    [Test]
    procedure Parse_QuotedWindowBits_ReadsValue;

    [Test]
    procedure Parse_ServerWindowBits8_IsAccepted;

    [Test]
    [TestCase('UnknownParam', 'permessage-deflate; foo', '|')]
    [TestCase('DuplicateParam', 'permessage-deflate; client_no_context_takeover; client_no_context_takeover', '|')]
    [TestCase('BitsTooSmall', 'permessage-deflate; server_max_window_bits=7', '|')]
    [TestCase('BitsTooLarge', 'permessage-deflate; server_max_window_bits=16', '|')]
    [TestCase('LeadingZero', 'permessage-deflate; server_max_window_bits=08', '|')]
    [TestCase('NotANumber', 'permessage-deflate; server_max_window_bits=abc', '|')]
    [TestCase('ClientBits8', 'permessage-deflate; client_max_window_bits=8', '|')]
    [TestCase('MissingValue', 'permessage-deflate; client_max_window_bits', '|')]
    [TestCase('TakeoverWithValue', 'permessage-deflate; server_no_context_takeover=1', '|')]
    [TestCase('TwoExtensions', 'permessage-deflate, x-foo', '|')]
    [TestCase('TrailingExtension', 'permessage-deflate; client_max_window_bits=9, x-foo', '|')]
    [TestCase('OtherExtension', 'x-foo', '|')]
    procedure Parse_InvalidResponse_RaisesHandshakeError(const Value: string);
  end;

implementation

uses
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.Client.Handshake.Deflate;

const
  FullResponse    = 'permessage-deflate; server_no_context_takeover; client_max_window_bits=9; server_max_window_bits=10';
  QuotedResponse  = 'permessage-deflate; client_max_window_bits="12"';
  ServerBits8     = 'permessage-deflate; server_max_window_bits=8';
  ExpectedClient  = 9;
  ExpectedServer  = 10;
  ExpectedQuoted  = 12;
  ExpectedBits8   = 8;
  RejectMessage   = 'RFC 7692 7: the client must fail the connection on this response';

procedure TWsDeflateResponseTests.Parse_AllParameters_ReadsValues;
begin
  const Params = TWsDeflateResponse.Parse(FullResponse);

  Assert.IsTrue(Params.IsEnabled);
  Assert.IsTrue(Params.ServerNoContextTakeover);
  Assert.IsFalse(Params.ClientNoContextTakeover);
  Assert.AreEqual(ExpectedClient, Params.ClientMaxWindowBits);
  Assert.AreEqual(ExpectedServer, Params.ServerMaxWindowBits);
end;

procedure TWsDeflateResponseTests.Parse_QuotedWindowBits_ReadsValue;
begin
  const Params = TWsDeflateResponse.Parse(QuotedResponse);

  Assert.AreEqual(ExpectedQuoted, Params.ClientMaxWindowBits);
end;

procedure TWsDeflateResponseTests.Parse_ServerWindowBits8_IsAccepted;
begin
  const Params = TWsDeflateResponse.Parse(ServerBits8);

  Assert.AreEqual(ExpectedBits8, Params.ServerMaxWindowBits);
end;

procedure TWsDeflateResponseTests.Parse_InvalidResponse_RaisesHandshakeError(const Value: string);
begin
  Assert.WillRaise(
    procedure
    begin
      TWsDeflateResponse.Parse(Value);
    end,
    EWebSocketHandshakeError,
    RejectMessage);
end;

end.
