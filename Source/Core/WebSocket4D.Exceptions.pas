unit WebSocket4D.Exceptions;

interface

uses
  System.SysUtils;

type
  EWebSocketError = class(Exception);

  EWebSocketHandshakeError = class(EWebSocketError);

  EWebSocketTransportError = class(EWebSocketError);

  EWebSocketCancelled = class(EWebSocketError);

  /// A library the connection needs cannot be used: its DLLs are missing, have an unsupported
  /// version or lack a function. Not a transport error on purpose: retrying cannot fix it.
  EWebSocketLibraryError = class(EWebSocketError)
  protected
    constructor CreateLibrary(const Kind: string; const Libraries: string; const Reason: string; const Hint: string);
  end;

  EWebSocketTlsLibraryError = class(EWebSocketLibraryError)
  public
    constructor Create(const Libraries: string; const Reason: string; const Hint: string);
  end;

  EWebSocketCompressionLibraryError = class(EWebSocketLibraryError)
  public
    constructor Create(const Libraries: string; const Reason: string; const Hint: string);
  end;

  EWebSocketProtocolError = class(EWebSocketError)
  private
    FCloseCode: Word;

  public
    constructor Create(const CloseCode: Word; const Msg: string);
    constructor CreateFmt(const CloseCode: Word; const Msg: string; const Args: array of const);

    property CloseCode: Word read FCloseCode;
  end;

implementation

const
  LibraryMessage         = 'Cannot use %s library %s: %s. %s';
  TlsLibraryKind         = 'TLS';
  CompressionLibraryKind = 'compression';

{ EWebSocketLibraryError }

constructor EWebSocketLibraryError.CreateLibrary(const Kind: string; const Libraries: string; const Reason: string; const Hint: string);
begin
  inherited CreateFmt(LibraryMessage, [Kind, Libraries, Reason, Hint]);
end;

{ EWebSocketTlsLibraryError }

constructor EWebSocketTlsLibraryError.Create(const Libraries: string; const Reason: string; const Hint: string);
begin
  inherited CreateLibrary(TlsLibraryKind, Libraries, Reason, Hint);
end;

{ EWebSocketCompressionLibraryError }

constructor EWebSocketCompressionLibraryError.Create(const Libraries: string; const Reason: string; const Hint: string);
begin
  inherited CreateLibrary(CompressionLibraryKind, Libraries, Reason, Hint);
end;

{ EWebSocketProtocolError }

constructor EWebSocketProtocolError.Create(const CloseCode: Word; const Msg: string);
begin
  inherited Create(Msg);
  FCloseCode := CloseCode;
end;

constructor EWebSocketProtocolError.CreateFmt(const CloseCode: Word; const Msg: string; const Args: array of const);
begin
  inherited CreateFmt(Msg, Args);
  FCloseCode := CloseCode;
end;

end.
