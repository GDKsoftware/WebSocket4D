unit WebSocket4D.SpscQueue;

interface

uses
  System.SysUtils,
  System.SyncObjs,
  WebSocket4D.Types,
  WebSocket4D.SpscQueue.Types;

type
  /// Lock-free single-producer/single-consumer ring of reusable message slots.
  /// The producer (reader thread) fills the slot at the tail in place and
  /// publishes it; the consumer reads the slot at the head in place and releases
  /// it. Slot buffers are kept between uses, so steady state allocates nothing.
  ///
  /// Memory ordering: on x86/x64 aligned native-size stores are atomic and are
  /// not reordered with earlier stores, and loads are not reordered with earlier
  /// loads. That is all publish (slot writes, then Tail) and release (slot reads,
  /// then Head) need. The only full fence is in the consumer wake-up path.
  TWsSpscQueue = class
  private const
    ReleaseWithoutPeekMessage = 'Release without a peeked message';

  private
    FSlots: TArray<TWsSlot>;
    FMask: NativeUInt;
    FCapacity: NativeUInt;
    FNotEmpty: TEvent;
    FIsShutdown: Boolean;
    FIdx: TWsQueueIndices;

    function GetCount: Integer;

  public
    constructor Create(const Capacity: Integer);
    destructor Destroy; override;

    function TryAcquire(out Slot: PWsSlot): Boolean;
    procedure Publish; inline;
    procedure WakeConsumer;
    procedure Shutdown;
    procedure Clear;

    function WaitPeek(out Msg: TWsMessage; const TimeoutMs: Cardinal): Boolean;
    function TryPeek(out Msg: TWsMessage): Boolean;
    procedure Release; inline;

    property Count: Integer read GetCount;
    property IsShutdown: Boolean read FIsShutdown;
  end;

implementation

uses
  System.Classes;

{ TWsSpscQueue }

constructor TWsSpscQueue.Create(const Capacity: Integer);
begin
  inherited Create;
  var RoundedCapacity: NativeUInt := 2;
  while RoundedCapacity < NativeUInt(Capacity) do
  begin
    RoundedCapacity := RoundedCapacity shl 1;
  end;

  SetLength(FSlots, RoundedCapacity);
  FCapacity := RoundedCapacity;
  FMask     := RoundedCapacity - 1;
  FNotEmpty := TEvent.Create(nil, False, False, '');
end;

destructor TWsSpscQueue.Destroy;
begin
  FNotEmpty.Free;
  inherited;
end;

function TWsSpscQueue.GetCount: Integer;
begin
  Result := Integer(FIdx.Tail - FIdx.Head);
end;

function TWsSpscQueue.TryAcquire(out Slot: PWsSlot): Boolean;
begin
  const Tail = FIdx.Tail;
  const IsFullByCache = (Tail - FIdx.HeadCache >= FCapacity);
  if IsFullByCache then
  begin
    FIdx.HeadCache := FIdx.Head;
    const IsFull = (Tail - FIdx.HeadCache >= FCapacity);
    if IsFull then
      Exit(False);
  end;

  Slot := @FSlots[Tail and FMask];
  Slot.Reset;
  Result := True;
end;

procedure TWsSpscQueue.Publish;
begin
  FIdx.Tail := FIdx.Tail + 1;
end;

procedure TWsSpscQueue.WakeConsumer;
begin
  // Store(Tail) followed by Load(ConsumerWaiting) is the one reordering x86
  // allows, so this needs a full fence. Paid once per socket read, not per message.
  MemoryBarrier;
  const IsConsumerWaiting = (FIdx.ConsumerWaiting <> 0);
  if IsConsumerWaiting then
  begin
    FNotEmpty.SetEvent;
  end;
end;

procedure TWsSpscQueue.Shutdown;
begin
  FIsShutdown := True;
  MemoryBarrier;
  FNotEmpty.SetEvent;
end;

procedure TWsSpscQueue.Clear;
begin
  FIdx.Head      := 0;
  FIdx.Tail      := 0;
  FIdx.HeadCache := 0;
  FIdx.TailCache := 0;
  FIsShutdown    := False;
  FNotEmpty.ResetEvent;
end;

function TWsSpscQueue.WaitPeek(out Msg: TWsMessage; const TimeoutMs: Cardinal): Boolean;
begin
  if TryPeek(Msg) then
    Exit(True);

  const Deadline = TThread.GetTickCount64 + TimeoutMs;
  repeat
    // Handshake with WakeConsumer: publish the waiting flag with a full fence
    // (AtomicExchange), then re-check the queue before sleeping.
    AtomicExchange(FIdx.ConsumerWaiting, 1);
    try
      if TryPeek(Msg) then
        Exit(True);
      if FIsShutdown then
        Exit(False);

      const CurrentTick = TThread.GetTickCount64;
      const IsExpired = (CurrentTick >= Deadline);
      if IsExpired then
        Exit(False);
      FNotEmpty.WaitFor(Cardinal(Deadline - CurrentTick));
    finally
      FIdx.ConsumerWaiting := 0;
    end;
  until False;
end;

function TWsSpscQueue.TryPeek(out Msg: TWsMessage): Boolean;
begin
  const Head = FIdx.Head;
  const IsEmptyByCache = (Head = FIdx.TailCache);
  if IsEmptyByCache then
  begin
    FIdx.TailCache := FIdx.Tail;
    const IsEmpty = (Head = FIdx.TailCache);
    if IsEmpty then
      Exit(False);
  end;

  const Slot: PWsSlot = @FSlots[Head and FMask];
  Msg.Opcode  := Slot.Opcode;
  Msg.Len     := Slot.Len;
  Msg.Payload := PByte(Slot.Buffer);
  Result := True;
end;

procedure TWsSpscQueue.Release;
begin
  Assert(FIdx.Head <> FIdx.Tail, ReleaseWithoutPeekMessage);
  FIdx.Head := FIdx.Head + 1;
end;

end.
