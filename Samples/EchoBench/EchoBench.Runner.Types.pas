unit EchoBench.Runner.Types;

interface

uses
  WebSocket4D.Types;

type
  TBenchCase = record
    Count: Integer;
    Size: Integer;
    IsText: Boolean;
    Mode: TWsDispatchMode;
    UseDeflate: Boolean;

    class function Create(const Count: Integer;
                          const Size: Integer;
                          const IsText: Boolean;
                          const Mode: TWsDispatchMode;
                          const UseDeflate: Boolean): TBenchCase; static;
    class function StandardCases: TArray<TBenchCase>; static;
  end;

  TBenchResult = record
    Received: Integer;
    IsOrdered: Boolean;
    ElapsedMs: Double;
  end;

implementation

{ TBenchCase }

class function TBenchCase.Create(const Count: Integer;
                                 const Size: Integer;
                                 const IsText: Boolean;
                                 const Mode: TWsDispatchMode;
                                 const UseDeflate: Boolean): TBenchCase;
begin
  Result.Count      := Count;
  Result.Size       := Size;
  Result.IsText     := IsText;
  Result.Mode       := Mode;
  Result.UseDeflate := UseDeflate;
end;

class function TBenchCase.StandardCases: TArray<TBenchCase>;
begin
  Result := [];
  for var Mode in [TWsDispatchMode.Poll, TWsDispatchMode.Thread] do
  begin
    Result := Result + [Create(5000000, 16, False, Mode, False),
                        Create(5000000, 100, False, Mode, False),
                        Create(5000000, 100, True, Mode, False),
                        Create(50000, 65536, False, Mode, False),
                        Create(10000, 1048576, False, Mode, False)];
  end;
  Result := Result + [Create(200000, 1000, True, TWsDispatchMode.Poll, True)];
end;

end.
