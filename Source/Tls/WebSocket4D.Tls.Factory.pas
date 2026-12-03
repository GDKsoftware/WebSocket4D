unit WebSocket4D.Tls.Factory;

interface

uses
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Session;

type
  /// The client asks for a new session on every Connect: a TLS session cannot
  /// be reused across TCP connections.
  IWsTlsFactory = interface
    ['{A4E9C35D-81B2-4F67-B0D8-5C3A72E19F46}']
    function CreateSession(const Options: TWsTlsOptions): IWsTlsSession;
  end;

implementation

end.
