unit WebSocket4D.Tls.Indy.Factory;

interface

uses
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Session,
  WebSocket4D.Tls.Factory;

type
  TWsIndyTlsFactory = class(TInterfacedObject, IWsTlsFactory)
  public
    function CreateSession(const Options: TWsTlsOptions): IWsTlsSession;
  end;

implementation

uses
  WebSocket4D.Tls.Indy,
  WebSocket4D.Tls.Indy.Loader;

{ TWsIndyTlsFactory }

function TWsIndyTlsFactory.CreateSession(const Options: TWsTlsOptions): IWsTlsSession;
begin
  TWsIndyLoader.Ensure;
  Result := TWsIndyTlsSession.Create(Options);
end;

end.
