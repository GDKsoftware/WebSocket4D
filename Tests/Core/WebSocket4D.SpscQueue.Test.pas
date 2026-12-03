unit WebSocket4D.SpscQueue.Test;

interface

uses
  DUnitX.TestFramework,
  WebSocket4D.SpscQueue;

type
  [TestFixture]
  TWsSpscQueueTests = class
  private const
    Capacity     = 64;
    MessageCount = 1000000;
    WaitMs       = 5000;

  private
    FQueue: TWsSpscQueue;

    procedure ProduceSequence;

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure TryAcquire_WhenFull_ReturnsFalse;

    [Test]
    procedure TryPeek_Empty_ReturnsFalse;

    [Test]
    procedure WaitPeek_EmptyQueue_TimesOut;

    [Test]
    procedure ProducerThread_ManyMessages_ArriveInOrder;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  WebSocket4D.Types,
  WebSocket4D.SpscQueue.Types;

const
  ShortWaitMs = 20;

procedure TWsSpscQueueTests.Setup;
begin
  FQueue := TWsSpscQueue.Create(Capacity);
end;

procedure TWsSpscQueueTests.TearDown;
begin
  FQueue.Free;
end;

procedure TWsSpscQueueTests.ProduceSequence;
begin
  for var Seq := 0 to MessageCount - 1 do
  begin
    var Slot: PWsSlot;
    while not FQueue.TryAcquire(Slot) do
    begin
      FQueue.WakeConsumer;
      TThread.Yield;
    end;
    Slot.Opcode := TWsOpcode.Binary;
    Slot.Append(@Seq, SizeOf(Seq));
    FQueue.Publish;
  end;
  FQueue.WakeConsumer;
end;

procedure TWsSpscQueueTests.TryAcquire_WhenFull_ReturnsFalse;
begin
  for var Index := 1 to Capacity do
  begin
    var Slot: PWsSlot;
    Assert.IsTrue(FQueue.TryAcquire(Slot));
    FQueue.Publish;
  end;

  var Extra: PWsSlot;
  const IsAcquired = FQueue.TryAcquire(Extra);

  Assert.IsFalse(IsAcquired);
end;

procedure TWsSpscQueueTests.TryPeek_Empty_ReturnsFalse;
begin
  var Msg: TWsMessage;

  const HasMessage = FQueue.TryPeek(Msg);

  Assert.IsFalse(HasMessage);
end;

procedure TWsSpscQueueTests.WaitPeek_EmptyQueue_TimesOut;
begin
  var Msg: TWsMessage;

  const HasMessage = FQueue.WaitPeek(Msg, ShortWaitMs);

  Assert.IsFalse(HasMessage);
end;

procedure TWsSpscQueueTests.ProducerThread_ManyMessages_ArriveInOrder;
begin
  const Producer = TThread.CreateAnonymousThread(ProduceSequence);
  Producer.FreeOnTerminate := False;
  Producer.Start;
  try
    var Expected := 0;
    var IsOrdered := True;
    var Msg: TWsMessage;
    while (Expected < MessageCount) and FQueue.WaitPeek(Msg, WaitMs) do
    begin
      const Actual = PInteger(Msg.Payload)^;
      IsOrdered := IsOrdered and (Actual = Expected);
      FQueue.Release;
      Inc(Expected);
    end;

    Assert.IsTrue(IsOrdered);
    Assert.AreEqual(MessageCount, Expected);
  finally
    Producer.WaitFor;
    Producer.Free;
  end;
end;

end.
