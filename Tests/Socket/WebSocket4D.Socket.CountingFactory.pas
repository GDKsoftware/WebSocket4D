unit WebSocket4D.Socket.CountingFactory;

interface

uses
  WebSocket4D.Socket;

type
  /// Test double: hands out the platform socket and counts how often it was asked.
  TWsCountingSocketFactory = class(TInterfacedObject, IWsSocketFactory)
  private
    FInner: IWsSocketFactory;
    FWrapCount: Integer;

  public
    constructor Create;

    function Wrap(const Handle: TWsSocketHandle): IWsSocket;

    property WrapCount: Integer read FWrapCount;
  end;

implementation

uses
  WebSocket4D.Defaults;

{ TWsCountingSocketFactory }

constructor TWsCountingSocketFactory.Create;
begin
  inherited Create;
  FInner := TWsDefaults.Platform;
end;

function TWsCountingSocketFactory.Wrap(const Handle: TWsSocketHandle): IWsSocket;
begin
  AtomicIncrement(FWrapCount);
  Result := FInner.Wrap(Handle);
end;

end.
