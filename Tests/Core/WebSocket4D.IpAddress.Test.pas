unit WebSocket4D.IpAddress.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsIpAddressTests = class
  public
    [Test]
    [TestCase('Ipv4', '127.0.0.1,True')]
    [TestCase('Ipv4Max', '255.255.255.255,True')]
    [TestCase('Ipv6Loopback', '::1,True')]
    [TestCase('Ipv6Full', '2001:db8::8a2e:370:7334,True')]
    [TestCase('HostName', 'example.com,False')]
    [TestCase('DottedHostName', 'a.b.c.d,False')]
    [TestCase('OctetTooLarge', '256.1.1.1,False')]
    [TestCase('LeadingZero', '01.2.3.4,False')]
    [TestCase('ThreeParts', '1.2.3,False')]
    [TestCase('NumericHost', '1234,False')]
    procedure IsLiteral_Host_ReturnsExpected(const Host: string; const Expected: Boolean);
  end;

implementation

uses
  WebSocket4D.IpAddress;

procedure TWsIpAddressTests.IsLiteral_Host_ReturnsExpected(const Host: string; const Expected: Boolean);
begin
  const Actual = TWsIpAddress.IsLiteral(Host);

  Assert.AreEqual(Expected, Actual);
end;

end.
