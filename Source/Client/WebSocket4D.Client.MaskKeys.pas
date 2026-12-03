unit WebSocket4D.Client.MaskKeys;

interface

type
  /// RFC 6455 10.3: mask keys must come from a strong entropy source. Keys are
  /// fetched from the OS CSPRNG 256 at a time so the per-frame cost is a load.
  TWsMaskKeys = record
  private type
    TGenRandom = function(const Buffer: Pointer; const BufferLength: Cardinal): Boolean; stdcall;

  private class var
    FGenRandom: TGenRandom;

  private
    FKeys: array[0..255] of Cardinal;
    FIndex: Integer;

    class function GenRandom: TGenRandom; static;
    procedure Refill;

  public
    procedure Init;
    function Next: Cardinal; inline;
  end;

implementation

uses
  System.SysUtils,
{$IFDEF MSWINDOWS}
  Winapi.Windows;
{$ELSE}
  System.Classes;
{$ENDIF}

const
  AdvApiLibrary            = 'advapi32.dll';
  GenRandomExport          = 'SystemFunction036';
  RandomUnavailableMessage = 'No OS random source available for WebSocket mask keys';

{ TWsMaskKeys }

class function TWsMaskKeys.GenRandom: TGenRandom;
begin
  if not Assigned(FGenRandom) then
  begin
{$IFDEF MSWINDOWS}
    const Module = LoadLibrary(AdvApiLibrary);
    FGenRandom := TGenRandom(GetProcAddress(Module, GenRandomExport));
{$ENDIF}
    if not Assigned(FGenRandom) then
      raise ENotSupportedException.Create(RandomUnavailableMessage);
  end;
  Result := FGenRandom;
end;

procedure TWsMaskKeys.Init;
begin
  FIndex := Length(FKeys);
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
  const Generate = GenRandom;
  const IsFilled = Generate(@FKeys[0], SizeOf(FKeys));
  if not IsFilled then
  begin
    RaiseLastOSError;
  end;
  FIndex := 0;
end;

end.
