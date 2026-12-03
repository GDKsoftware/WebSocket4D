unit WebSocket4D.Watchdog;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs;

type
  /// Runs OnExpired once on its own thread when TimeoutMs passes before Disarm. Used to cut off a
  /// blocking call that has no deadline of its own, by closing the resource it waits on.
  TWsWatchdog = class
  private
    FTimeoutMs: Integer;
    FOnExpired: TProc;
    FWakeUp: TEvent;
    FThread: TThread;
    FHasFired: Boolean;

    procedure Watch;

  public
    constructor Create(const TimeoutMs: Integer; const OnExpired: TProc);
    destructor Destroy; override;

    /// Stops the watchdog and waits for its thread. When it returns, OnExpired has either run to
    /// completion or will never run. Safe to call more than once.
    procedure Disarm;

    /// Read after Disarm: written by the watchdog thread, published by joining it.
    property HasFired: Boolean read FHasFired;
  end;

implementation

const
  WatchdogThreadName = 'WebSocket4D.Watchdog';

{ TWsWatchdog }

constructor TWsWatchdog.Create(const TimeoutMs: Integer; const OnExpired: TProc);
begin
  inherited Create;
  FTimeoutMs := TimeoutMs;
  FOnExpired := OnExpired;
  FWakeUp    := TEvent.Create(nil, True, False, '');
  FThread    := TThread.CreateAnonymousThread(Watch);
  FThread.FreeOnTerminate := False;
  FThread.Start;
end;

destructor TWsWatchdog.Destroy;
begin
  Disarm;
  FWakeUp.Free;
  inherited;
end;

procedure TWsWatchdog.Watch;
begin
  TThread.NameThreadForDebugging(WatchdogThreadName);
  const WaitResult = FWakeUp.WaitFor(FTimeoutMs);
  const IsExpired = (WaitResult = TWaitResult.wrTimeout);
  if IsExpired then
  begin
    FHasFired := True;
    FOnExpired();
  end;
end;

procedure TWsWatchdog.Disarm;
begin
  if not Assigned(FThread) then
    Exit;

  FWakeUp.SetEvent;
  FThread.WaitFor;
  FreeAndNil(FThread);
end;

end.
