unit WebSocket4D.Watchdog.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsWatchdogTests = class
  public
    [Test]
    procedure Disarm_BeforeTimeout_NeverFires;

    [Test]
    procedure Timeout_Passes_RunsOnExpiredOnce;

    [Test]
    procedure Disarm_CalledTwice_DoesNotRaise;
  end;

implementation

uses
  System.SyncObjs,
  WebSocket4D.Watchdog;

const
  LongTimeoutMs  = 60000;
  ShortTimeoutMs = 20;
  WaitMs         = 5000;

{ TWsWatchdogTests }

procedure TWsWatchdogTests.Disarm_BeforeTimeout_NeverFires;
begin
  var Calls := 0;
  const Watchdog = TWsWatchdog.Create(LongTimeoutMs,
    procedure
    begin
      Inc(Calls);
    end);
  try
    Watchdog.Disarm;

    Assert.IsFalse(Watchdog.HasFired);
    Assert.AreEqual(0, Calls);
  finally
    Watchdog.Free;
  end;
end;

procedure TWsWatchdogTests.Timeout_Passes_RunsOnExpiredOnce;
begin
  var Calls := 0;
  const Expired = TEvent.Create(nil, True, False, '');
  const Watchdog = TWsWatchdog.Create(ShortTimeoutMs,
    procedure
    begin
      Inc(Calls);
      Expired.SetEvent;
    end);
  try
    const WaitResult = Expired.WaitFor(WaitMs);
    Watchdog.Disarm;

    Assert.AreEqual<TWaitResult>(TWaitResult.wrSignaled, WaitResult);
    Assert.IsTrue(Watchdog.HasFired);
    Assert.AreEqual(1, Calls);
  finally
    Watchdog.Free;
    Expired.Free;
  end;
end;

procedure TWsWatchdogTests.Disarm_CalledTwice_DoesNotRaise;
begin
  const Watchdog = TWsWatchdog.Create(LongTimeoutMs,
    procedure
    begin
    end);
  try
    Watchdog.Disarm;

    Assert.WillNotRaise(
      procedure
      begin
        Watchdog.Disarm;
      end);
  finally
    Watchdog.Free;
  end;
end;

end.
