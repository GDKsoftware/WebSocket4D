unit EchoBench.Server.Types;

interface

uses
  System.SysUtils;

type
  TBenchFrame = record
    Opcode: Byte;
    Payload: TBytes;
    IsCompressed: Boolean;
  end;

  TBenchRequest = record
    Count: Integer;
    Size: Integer;
    IsText: Boolean;
  end;

implementation

end.
