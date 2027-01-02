unit WebSocket4D.Defaults;

interface

uses
  WebSocket4D.Platform,
  WebSocket4D.Tls.Factory,
  WebSocket4D.Client;

type
  /// The platform for the target the code is compiled for, TWsWindowsPlatform on Windows and
  /// TWsLinuxPlatform on Linux, with the TaurusTLS backend on both. This is the one unit in
  /// WebSocket4D that chooses by platform, and it is optional: an application that passes
  /// its own IWsPlatform and IWsTlsFactory to TWebSocketClient.Create does not need it.
  TWsDefaults = record
  public
    class function Platform: IWsPlatform; static;
    class function TlsFactory: IWsTlsFactory; static;
    /// TWebSocketClient.Create(TlsFactory, Platform).
    class function CreateClient: TWebSocketClient; overload; static;
    /// The default platform with another TLS backend.
    class function CreateClient(const TlsFactory: IWsTlsFactory): TWebSocketClient; overload; static;
  end;

implementation

// The platform choice: a uses clause and one alias, never code in a method body
// (see "Platform-specific code" in coding-rules.md).
uses
{$IFDEF MSWINDOWS}
  WebSocket4D.Platform.Windows,
{$ENDIF}
{$IFDEF LINUX}
  WebSocket4D.Platform.Linux,
{$ENDIF}
  WebSocket4D.Tls.TaurusTLS.Factory;

type
{$IFDEF MSWINDOWS}
  TNativePlatform = TWsWindowsPlatform;
{$ENDIF}
{$IFDEF LINUX}
  TNativePlatform = TWsLinuxPlatform;
{$ENDIF}

{ TWsDefaults }

class function TWsDefaults.Platform: IWsPlatform;
begin
  Result := TNativePlatform.Create;
end;

class function TWsDefaults.TlsFactory: IWsTlsFactory;
begin
  Result := TWsTaurusTlsFactory.Create;
end;

class function TWsDefaults.CreateClient: TWebSocketClient;
begin
  Result := CreateClient(TlsFactory);
end;

class function TWsDefaults.CreateClient(const TlsFactory: IWsTlsFactory): TWebSocketClient;
begin
  Result := TWebSocketClient.Create(TlsFactory, Platform);
end;

end.
