unit WebSocket4D.Deadline;

interface

uses
  System.Diagnostics;

type
  /// A point in time a sequence of steps must finish by, measured on the monotonic clock.
  TWsDeadline = record
  private
    FStopwatch: TStopwatch;
    FTimeoutMs: Integer;

  public
    class function Start(const TimeoutMs: Integer): TWsDeadline; static;

    /// Milliseconds left, never below zero.
    function RemainingMs: Integer;
    function IsExpired: Boolean;
  end;

implementation

uses
  System.Math;

{ TWsDeadline }

class function TWsDeadline.Start(const TimeoutMs: Integer): TWsDeadline;
begin
  Result.FTimeoutMs := TimeoutMs;
  Result.FStopwatch := TStopwatch.StartNew;
end;

function TWsDeadline.RemainingMs: Integer;
begin
  const ElapsedMs = FStopwatch.ElapsedMilliseconds;
  const Remaining = Int64(FTimeoutMs) - ElapsedMs;
  Result := Integer(Max(Remaining, 0));
end;

function TWsDeadline.IsExpired: Boolean;
begin
  Result := (RemainingMs = 0);
end;

end.
