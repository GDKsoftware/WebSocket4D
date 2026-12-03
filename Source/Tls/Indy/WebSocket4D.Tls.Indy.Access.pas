unit WebSocket4D.Tls.Indy.Access;

interface

uses
  IdSSLOpenSSL,
  IdSSLOpenSSLHeaders;

type
  /// Indy keeps the PSSL and SSL_CTX handles protected. The Indy session needs
  /// the PSSL for direct non-blocking SSL_read/SSL_write after the handshake,
  /// and the SSL_CTX to load the Windows root store. Re-check on Indy upgrades.
  TIdSSLSocketAccess = class(TIdSSLSocket)
  public
    function SslHandle: PSSL;
  end;

  TIdSSLContextAccess = class(TIdSSLContext)
  public
    function ContextHandle: PSSL_CTX;
  end;

implementation

{ TIdSSLSocketAccess }

function TIdSSLSocketAccess.SslHandle: PSSL;
begin
  Result := fSSL;
end;

{ TIdSSLContextAccess }

function TIdSSLContextAccess.ContextHandle: PSSL_CTX;
begin
  Result := fContext;
end;

end.
