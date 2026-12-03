unit WebSocket4D.IpAddress;

interface

type
  /// Tells a host name from an IP address literal. Hosts reach this already
  /// stripped of IPv6 brackets, and a host name can never contain a colon.
  TWsIpAddress = record
  private const
    Ipv4PartCount = 4;
    MaxOctet      = 255;
    MaxOctetLen   = 3;

  private
    class function IsOctet(const Part: string): Boolean; static;

  public
    class function IsIpv4(const Host: string): Boolean; static;
    class function IsIpv6(const Host: string): Boolean; static;
    class function IsLiteral(const Host: string): Boolean; static;
  end;

implementation

uses
  System.SysUtils;

const
  Ipv4Separator = '.';
  Ipv6Separator = ':';

{ TWsIpAddress }

class function TWsIpAddress.IsIpv4(const Host: string): Boolean;
begin
  const Parts = Host.Split([Ipv4Separator]);
  const HasFourParts = (Length(Parts) = Ipv4PartCount);
  if not HasFourParts then
    Exit(False);

  for var Part in Parts do
  begin
    if not IsOctet(Part) then
      Exit(False);
  end;
  Result := True;
end;

class function TWsIpAddress.IsIpv6(const Host: string): Boolean;
begin
  Result := Host.Contains(Ipv6Separator);
end;

class function TWsIpAddress.IsLiteral(const Host: string): Boolean;
begin
  Result := (IsIpv6(Host) or IsIpv4(Host));
end;

class function TWsIpAddress.IsOctet(const Part: string): Boolean;
begin
  const HasValidLength = ((Part.Length >= 1) and (Part.Length <= MaxOctetLen));
  if not HasValidLength then
    Exit(False);

  var Value := 0;
  const IsNumber = TryStrToInt(Part, Value);
  const IsCanonical = (IsNumber and (IntToStr(Value) = Part));
  Result := (IsCanonical and (Value <= MaxOctet));
end;

end.
