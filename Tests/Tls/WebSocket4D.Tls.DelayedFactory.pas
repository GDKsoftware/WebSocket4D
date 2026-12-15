unit WebSocket4D.Tls.DelayedFactory;

interface

uses
  IdTCPClient,
  WebSocket4D.Socket,
  WebSocket4D.Tls.Types,
  WebSocket4D.Tls.Session,
  WebSocket4D.Tls.Factory;

type
  /// Wraps another backend and stalls it at chosen points, so a test can make the handshake
  /// deadline pass before the TCP connect or after the upgrade response has been read. It hands
  /// out itself as the session. Without an inner factory, Attach installs no TLS handler at all.
  TWsDelayedTlsFactory = class(TInterfacedObject, IWsTlsFactory, IWsTlsSession)
  private
    FInner: IWsTlsFactory;
    FSession: IWsTlsSession;
    FCreateDelayMs: Integer;
    FReadDelayMs: Integer;
    FIsAttached: Boolean;
    FHasDelayedRead: Boolean;

  public
    constructor Create(const Inner: IWsTlsFactory; const CreateDelayMs: Integer; const ReadDelayMs: Integer);

    function CreateSession(const Options: TWsTlsOptions): IWsTlsSession;
    procedure Attach(const Client: TIdTCPClient; const Host: string);
    procedure PrepareIo(const Socket: IWsSocket);
    function Read(const Buffer: PByte; const Count: Integer): TWsTlsIo;
    function Write(const Buffer: PByte; const Count: Integer): TWsTlsIo;

    property IsAttached: Boolean read FIsAttached;
    property HasDelayedRead: Boolean read FHasDelayedRead;
  end;

implementation

uses
  System.Classes;

{ TWsDelayedTlsFactory }

constructor TWsDelayedTlsFactory.Create(const Inner: IWsTlsFactory; const CreateDelayMs: Integer; const ReadDelayMs: Integer);
begin
  inherited Create;
  FInner         := Inner;
  FCreateDelayMs := CreateDelayMs;
  FReadDelayMs   := ReadDelayMs;
end;

function TWsDelayedTlsFactory.CreateSession(const Options: TWsTlsOptions): IWsTlsSession;
begin
  TThread.Sleep(FCreateDelayMs);
  if Assigned(FInner) then
  begin
    FSession := FInner.CreateSession(Options);
  end;
  Result := Self;
end;

procedure TWsDelayedTlsFactory.Attach(const Client: TIdTCPClient; const Host: string);
begin
  FIsAttached := True;
  if Assigned(FSession) then
  begin
    FSession.Attach(Client, Host);
  end;
end;

procedure TWsDelayedTlsFactory.PrepareIo(const Socket: IWsSocket);
begin
  FSession.PrepareIo(Socket);
end;

function TWsDelayedTlsFactory.Read(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  Result := FSession.Read(Buffer, Count);
  const HasData = (Result.Status = TWsTlsStatus.Data);
  if HasData then
  begin
    TThread.Sleep(FReadDelayMs);
    FHasDelayedRead := True;
  end;
end;

function TWsDelayedTlsFactory.Write(const Buffer: PByte; const Count: Integer): TWsTlsIo;
begin
  Result := FSession.Write(Buffer, Count);
end;

end.
