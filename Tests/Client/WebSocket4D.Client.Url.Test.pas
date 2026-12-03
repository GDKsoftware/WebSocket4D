unit WebSocket4D.Client.Url.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsUrlTests = class
  public
    [Test]
    [TestCase('Plain', 'ws://example.com,False,example.com,80,/')]
    [TestCase('SecureQuery', 'wss://gateway.discord.gg/?v=10&encoding=json,True,gateway.discord.gg,443,/?v=10&encoding=json')]
    [TestCase('QueryNoPath', 'wss://host?x=1,True,host,443,/?x=1')]
    [TestCase('Port', 'ws://127.0.0.1:9123/bench,False,127.0.0.1,9123,/bench')]
    [TestCase('Ipv6', 'ws://[::1]:8080/a,False,::1,8080,/a')]
    [TestCase('Ipv6NoPort', 'wss://[::1]/a,True,::1,443,/a')]
    procedure Parse_Url_SplitsParts(const Url: string;
                                    const IsSecure: Boolean;
                                    const Host: string;
                                    const Port: Integer;
                                    const Resource: string);

    [Test]
    [TestCase('FtpScheme', 'ftp://example.com')]
    [TestCase('NoScheme', 'example.com')]
    [TestCase('BadPort', 'ws://example.com:abc/')]
    [TestCase('PortTooLarge', 'ws://example.com:70000/')]
    [TestCase('EmptyHost', 'ws:///path')]
    [TestCase('FragmentInPath', 'ws://example.com/a#x')]
    [TestCase('FragmentAfterHost', 'ws://example.com#x')]
    [TestCase('UserInfo', 'ws://user:pw@example.com/')]
    [TestCase('UserOnly', 'ws://user@example.com/')]
    [TestCase('Space', 'ws://example.com/a b')]
    procedure Parse_InvalidUrl_RaisesError(const Url: string);

    [Test]
    procedure Parse_CrLfInUrl_RaisesError;

    [Test]
    [TestCase('DefaultPort', 'wss://example.com/x,example.com')]
    [TestCase('CustomPort', 'ws://example.com:8080/x,example.com:8080')]
    [TestCase('Ipv6', 'ws://[::1]:8080/x,[::1]:8080')]
    procedure HostHeader_Url_ReturnsHeaderValue(const Url: string; const Expected: string);

    [Test]
    [TestCase('Present', 'wss://gateway.discord.gg/?v=10&compress=zstd-stream,compress,zstd-stream,True')]
    [TestCase('First', 'wss://gateway.discord.gg/?compress=zlib-stream&v=10,compress,zlib-stream,True')]
    [TestCase('Missing', 'wss://gateway.discord.gg/?v=10,compress,,False')]
    [TestCase('NoQuery', 'wss://gateway.discord.gg/path,compress,,False')]
    [TestCase('LongerName', 'wss://gateway.discord.gg/?xcompress=zlib-stream,compress,,False')]
    [TestCase('NoValue', 'wss://gateway.discord.gg/?compress&v=10,compress,,True')]
    [TestCase('EmptyParameters', 'wss://gateway.discord.gg/?&&compress=zstd-stream,compress,zstd-stream,True')]
    procedure TryGetQueryValue_Url_FindsExactParameter(const Url: string; const Name: string; const ExpectedValue: string; const IsExpectedFound: Boolean);
  end;

implementation

uses
  WebSocket4D.Exceptions,
  WebSocket4D.Client.Url;

procedure TWsUrlTests.Parse_Url_SplitsParts(const Url: string;
                                            const IsSecure: Boolean;
                                            const Host: string;
                                            const Port: Integer;
                                            const Resource: string);
begin
  const Parsed = TWsUrl.Parse(Url);

  Assert.AreEqual(IsSecure, Parsed.IsSecure);
  Assert.AreEqual(Host, Parsed.Host);
  Assert.AreEqual(Port, Integer(Parsed.Port));
  Assert.AreEqual(Resource, Parsed.Resource);
end;

procedure TWsUrlTests.Parse_InvalidUrl_RaisesError(const Url: string);
begin
  Assert.WillRaise(
    procedure
    begin
      TWsUrl.Parse(Url);
    end,
    EWebSocketError);
end;

procedure TWsUrlTests.HostHeader_Url_ReturnsHeaderValue(const Url: string; const Expected: string);
begin
  const Parsed = TWsUrl.Parse(Url);

  const Actual = Parsed.HostHeader;

  Assert.AreEqual(Expected, Actual);
end;

procedure TWsUrlTests.TryGetQueryValue_Url_FindsExactParameter(const Url: string; const Name: string; const ExpectedValue: string; const IsExpectedFound: Boolean);
begin
  const Parsed = TWsUrl.Parse(Url);

  var Value: string;
  const IsFound = Parsed.TryGetQueryValue(Name, Value);

  Assert.AreEqual(IsExpectedFound, IsFound);
  Assert.AreEqual(ExpectedValue, Value);
end;

procedure TWsUrlTests.Parse_CrLfInUrl_RaisesError;
begin
  const Url = 'ws://example.com/a'#13#10'X-Injected: 1';

  Assert.WillRaise(
    procedure
    begin
      TWsUrl.Parse(Url);
    end,
    EWebSocketError);
end;

end.
