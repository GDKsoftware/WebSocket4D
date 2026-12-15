unit WebSocket4D.Tls.Session;

interface

uses
  IdTCPClient,
  WebSocket4D.Socket,
  WebSocket4D.Tls.Types;

type
  /// One TLS connection. The transport calls Read/Write under its own lock on a
  /// non-blocking socket, so implementations must not block or lock themselves.
  IWsTlsSession = interface
    ['{6C1B7E2A-3F0D-4C8B-9A51-2E7D4B9F0C13}']
    /// Installs a TIdSSLIOHandlerSocketBase on Client before it connects. The
    /// transport connects TCP first and then runs the handshake by clearing
    /// PassThrough, so the handshake can be cut off at the handshake deadline.
    procedure Attach(const Client: TIdTCPClient; const Host: string);
    /// Runs after the handshake, before the socket is switched to non-blocking. Socket is
    /// the connection's socket; its LastError tells a bare TCP FIN from a failed call.
    procedure PrepareIo(const Socket: IWsSocket);
    function Read(const Buffer: PByte; const Count: Integer): TWsTlsIo;
    function Write(const Buffer: PByte; const Count: Integer): TWsTlsIo;
  end;

implementation

end.
