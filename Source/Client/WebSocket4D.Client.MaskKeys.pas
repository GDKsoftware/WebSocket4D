unit WebSocket4D.Client.MaskKeys;

interface

uses
  WebSocket4D.Platform;

type
  /// RFC 6455 10.3: mask keys must come from a strong entropy source. Keys are
  /// fetched from the OS CSPRNG through IWsPlatform.FillRandom, 256 at a time, so
  /// the per-frame cost is a load.
  TWsMaskKeys = record
  private
    FPlatform: IWsPlatform;
    FKeys: array[0..255] of Cardinal;
    FIndex: Integer;

    procedure Refill;

  public
    procedure Init(const Platform: IWsPlatform);
    function Next: Cardinal; inline;
  end;

implementation

{ TWsMaskKeys }

procedure TWsMaskKeys.Init(const Platform: IWsPlatform);
begin
  FPlatform := Platform;
  FIndex    := Length(FKeys);
end;

function TWsMaskKeys.Next: Cardinal;
begin
  const IsExhausted = (FIndex >= Length(FKeys));
  if IsExhausted then
  begin
    Refill;
  end;
  Result := FKeys[FIndex];
  Inc(FIndex);
end;

procedure TWsMaskKeys.Refill;
begin
  FPlatform.FillRandom(@FKeys[0], SizeOf(FKeys));
  FIndex := 0;
end;

end.
