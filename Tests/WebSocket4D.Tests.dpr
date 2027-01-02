program WebSocket4D.Tests;

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  WebSocket4D.Types in '..\Source\Core\WebSocket4D.Types.pas',
  WebSocket4D.Exceptions in '..\Source\Core\WebSocket4D.Exceptions.pas',
  WebSocket4D.Utf8 in '..\Source\Core\WebSocket4D.Utf8.pas',
  WebSocket4D.IpAddress in '..\Source\Core\WebSocket4D.IpAddress.pas',
  WebSocket4D.FrameHeader in '..\Source\Core\WebSocket4D.FrameHeader.pas',
  WebSocket4D.Mask in '..\Source\Core\WebSocket4D.Mask.pas',
  WebSocket4D.Client.MaskKeys in '..\Source\Client\WebSocket4D.Client.MaskKeys.pas',
  WebSocket4D.ClosePayload in '..\Source\Core\WebSocket4D.ClosePayload.pas',
  WebSocket4D.SpscQueue.Types in '..\Source\Core\WebSocket4D.SpscQueue.Types.pas',
  WebSocket4D.SpscQueue in '..\Source\Core\WebSocket4D.SpscQueue.pas',
  WebSocket4D.Client.Url in '..\Source\Client\WebSocket4D.Client.Url.pas',
  WebSocket4D.Client.Handshake.Types in '..\Source\Client\WebSocket4D.Client.Handshake.Types.pas',
  WebSocket4D.Client.Handshake.Deflate in '..\Source\Client\WebSocket4D.Client.Handshake.Deflate.pas',
  WebSocket4D.Client.Handshake in '..\Source\Client\WebSocket4D.Client.Handshake.pas',
  WebSocket4D.OutputBuffer in '..\Source\Core\WebSocket4D.OutputBuffer.pas',
  WebSocket4D.Inflater in '..\Source\Core\WebSocket4D.Inflater.pas',
  WebSocket4D.Zstd.Types in '..\Source\Core\WebSocket4D.Zstd.Types.pas',
  WebSocket4D.LibraryLoader in '..\Source\Core\WebSocket4D.LibraryLoader.pas',
  WebSocket4D.Zstd.Loader in '..\Source\Core\WebSocket4D.Zstd.Loader.pas',
  WebSocket4D.Zstd.Inflater in '..\Source\Core\WebSocket4D.Zstd.Inflater.pas',
  WebSocket4D.Deflater.Types in '..\Source\Core\WebSocket4D.Deflater.Types.pas',
  WebSocket4D.Deflater in '..\Source\Core\WebSocket4D.Deflater.pas',
  WebSocket4D.Reader.Types in '..\Source\Core\WebSocket4D.Reader.Types.pas',
  WebSocket4D.Reader in '..\Source\Core\WebSocket4D.Reader.pas',
  WebSocket4D.Deadline in '..\Source\Core\WebSocket4D.Deadline.pas',
  WebSocket4D.Watchdog in '..\Source\Core\WebSocket4D.Watchdog.pas',
  WebSocket4D.Tls.Types in '..\Source\Tls\WebSocket4D.Tls.Types.pas',
  WebSocket4D.Tls.Session in '..\Source\Tls\WebSocket4D.Tls.Session.pas',
  WebSocket4D.Tls.Factory in '..\Source\Tls\WebSocket4D.Tls.Factory.pas',
  WebSocket4D.Socket in '..\Source\Socket\WebSocket4D.Socket.pas',
  WebSocket4D.Platform in '..\Source\Platform\WebSocket4D.Platform.pas',
  WebSocket4D.Tls.TaurusTLS.Loader in '..\Source\Tls\TaurusTLS\WebSocket4D.Tls.TaurusTLS.Loader.pas',
  WebSocket4D.Tls.TaurusTLS in '..\Source\Tls\TaurusTLS\WebSocket4D.Tls.TaurusTLS.pas',
  WebSocket4D.Tls.TaurusTLS.Factory in '..\Source\Tls\TaurusTLS\WebSocket4D.Tls.TaurusTLS.Factory.pas',
{$IFDEF MSWINDOWS}
  WebSocket4D.Socket.Winsock in '..\Source\Socket\WebSocket4D.Socket.Winsock.pas',
  WebSocket4D.Platform.Windows in '..\Source\Platform\WebSocket4D.Platform.Windows.pas',
{$ENDIF}
{$IFDEF LINUX}
  WebSocket4D.Socket.Linux in '..\Source\Socket\WebSocket4D.Socket.Linux.pas',
  WebSocket4D.Platform.Linux in '..\Source\Platform\WebSocket4D.Platform.Linux.pas',
{$ENDIF}
  WebSocket4D.Client.Transport in '..\Source\Client\WebSocket4D.Client.Transport.pas',
  WebSocket4D.Client in '..\Source\Client\WebSocket4D.Client.pas',
  WebSocket4D.Defaults in '..\Source\WebSocket4D.Defaults.pas',
  WebSocket4D.FrameHeader.Test in 'Core\WebSocket4D.FrameHeader.Test.pas',
  WebSocket4D.Mask.Test in 'Core\WebSocket4D.Mask.Test.pas',
  WebSocket4D.Utf8.Test in 'Core\WebSocket4D.Utf8.Test.pas',
  WebSocket4D.ClosePayload.Test in 'Core\WebSocket4D.ClosePayload.Test.pas',
  WebSocket4D.Client.Url.Test in 'Client\WebSocket4D.Client.Url.Test.pas',
  WebSocket4D.Socket.CountingFactory in 'Socket\WebSocket4D.Socket.CountingFactory.pas',
  WebSocket4D.Socket.Test in 'Socket\WebSocket4D.Socket.Test.pas',
  WebSocket4D.Client.Transport.Test in 'Client\WebSocket4D.Client.Transport.Test.pas',
  WebSocket4D.Tls.TaurusTLS.Loader.Test in 'Tls\TaurusTLS\WebSocket4D.Tls.TaurusTLS.Loader.Test.pas',
  WebSocket4D.Client.Handshake.Test in 'Client\WebSocket4D.Client.Handshake.Test.pas',
  WebSocket4D.Client.Handshake.Deflate.Test in 'Client\WebSocket4D.Client.Handshake.Deflate.Test.pas',
  WebSocket4D.Inflater.Test in 'Core\WebSocket4D.Inflater.Test.pas',
  WebSocket4D.Zstd.TestFactory in 'Core\WebSocket4D.Zstd.TestFactory.pas',
  WebSocket4D.Zstd.Loader.Test in 'Core\WebSocket4D.Zstd.Loader.Test.pas',
  WebSocket4D.Zstd.Inflater.Test in 'Core\WebSocket4D.Zstd.Inflater.Test.pas',
  WebSocket4D.Deadline.Test in 'Core\WebSocket4D.Deadline.Test.pas',
  WebSocket4D.Watchdog.Test in 'Core\WebSocket4D.Watchdog.Test.pas',
  WebSocket4D.SpscQueue.Test in 'Core\WebSocket4D.SpscQueue.Test.pas',
  WebSocket4D.Reader.Test in 'Core\WebSocket4D.Reader.Test.pas',
  WebSocket4D.Exceptions.Test in 'Core\WebSocket4D.Exceptions.Test.pas',
  WebSocket4D.IpAddress.Test in 'Core\WebSocket4D.IpAddress.Test.pas',
  WebSocket4D.Tls.DelayedFactory in 'Tls\WebSocket4D.Tls.DelayedFactory.pas',
  WebSocket4D.Tls.TaurusTLS.TestCertificate in 'Tls\TaurusTLS\WebSocket4D.Tls.TaurusTLS.TestCertificate.pas',
  WebSocket4D.Client.TlsServer.Test in 'Client\WebSocket4D.Client.TlsServer.Test.pas',
  WebSocket4D.Client.TlsVerification.Test in 'Client\WebSocket4D.Client.TlsVerification.Test.pas',
{$IFDEF LINUX}
  WebSocket4D.Socket.Linux.SigPipeCounter in 'Socket\WebSocket4D.Socket.Linux.SigPipeCounter.pas',
  WebSocket4D.Client.TlsDisconnect.Linux.Test in 'Client\WebSocket4D.Client.TlsDisconnect.Linux.Test.pas',
{$ENDIF}
  WebSocket4D.Client.TestServer in 'Client\WebSocket4D.Client.TestServer.pas',
  WebSocket4D.Client.TrickleServer in 'Client\WebSocket4D.Client.TrickleServer.pas',
  WebSocket4D.Client.StalledServer in 'Client\WebSocket4D.Client.StalledServer.pas',
  WebSocket4D.Client.StallScenario in 'Client\WebSocket4D.Client.StallScenario.pas',
  WebSocket4D.Client.CloseRecorder in 'Client\WebSocket4D.Client.CloseRecorder.pas',
  WebSocket4D.Client.Test in 'Client\WebSocket4D.Client.Test.pas';

begin
  try
    TDUnitX.CheckCommandLine;
    const Runner = TDUnitX.CreateRunner;
    Runner.UseRTTI := True;
    Runner.AddLogger(TDUnitXConsoleLogger.Create(True));
    Runner.FailsOnNoAsserts := False;
    const Results = Runner.Execute;
    if not Results.AllPassed then
    begin
      ExitCode := EXIT_ERRORS;
    end;
  except
    on E: Exception do
    begin
      const ErrorLine = Format('%s: %s', [E.ClassName, E.Message]);
      Writeln(ErrorLine);
      ExitCode := EXIT_ERRORS;
    end;
  end;
end.
