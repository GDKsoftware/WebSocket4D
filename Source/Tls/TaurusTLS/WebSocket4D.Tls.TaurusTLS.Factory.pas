unit WebSocket4D.Tls.TaurusTLS.Factory;

interface

uses
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Session,
  WebSocket4D.Tls.Factory;

type
  TWsTaurusTlsFactory = class(TInterfacedObject, IWsTlsFactory)
  public
    function CreateSession(const Options: TWsTlsOptions): IWsTlsSession;
  end;

implementation

uses
  WebSocket4D.Tls.TaurusTLS,
  WebSocket4D.Tls.TaurusTLS.Loader;

{ TWsTaurusTlsFactory }

function TWsTaurusTlsFactory.CreateSession(const Options: TWsTlsOptions): IWsTlsSession;
begin
  TWsTaurusLoader.Ensure;
  Result := TWsTaurusTlsSession.Create(Options);
end;

end.
