unit WebSocket4D.Deadline.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsDeadlineTests = class
  public
    [Test]
    procedure Start_FreshDeadline_IsNotExpired;

    [Test]
    procedure RemainingMs_AfterTimeout_IsZeroAndExpired;
  end;

implementation

uses
  System.Classes,
  WebSocket4D.Deadline;

const
  LongTimeoutMs  = 60000;
  ShortTimeoutMs = 20;
  PastTimeoutMs  = 60;

{ TWsDeadlineTests }

procedure TWsDeadlineTests.Start_FreshDeadline_IsNotExpired;
begin
  const Deadline = TWsDeadline.Start(LongTimeoutMs);

  const RemainingMs = Deadline.RemainingMs;

  Assert.IsFalse(Deadline.IsExpired);
  Assert.IsTrue(RemainingMs > 0);
  Assert.IsTrue(RemainingMs <= LongTimeoutMs);
end;

procedure TWsDeadlineTests.RemainingMs_AfterTimeout_IsZeroAndExpired;
begin
  const Deadline = TWsDeadline.Start(ShortTimeoutMs);

  TThread.Sleep(PastTimeoutMs);

  Assert.AreEqual(0, Deadline.RemainingMs);
  Assert.IsTrue(Deadline.IsExpired);
end;

end.
