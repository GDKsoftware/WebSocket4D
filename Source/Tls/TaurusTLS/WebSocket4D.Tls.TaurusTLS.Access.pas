unit WebSocket4D.Tls.TaurusTLS.Access;

interface

uses
  TaurusTLS,
  TaurusTLSHeaders_types;

type
  /// TaurusTLS keeps the PSSL handle strict protected. The TaurusTLS session needs it to
  /// run SSL_read_ex/SSL_write_ex itself on a non-blocking socket after the
  /// handshake. Re-check this field on every TaurusTLS upgrade.
  TTaurusTLSSocketAccess = class(TTaurusTLSSocket)
  public
    function SslHandle: PSSL;
  end;

implementation

{ TTaurusTLSSocketAccess }

function TTaurusTLSSocketAccess.SslHandle: PSSL;
begin
  Result := fSSL;
end;

end.
