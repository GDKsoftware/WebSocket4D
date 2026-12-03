unit WebSocket4D.Exceptions.Test;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWsExceptionsTests = class
  public
    [Test]
    procedure TlsLibraryError_Hierarchy_IsWebSocketError;

    [Test]
    procedure TlsLibraryError_Hierarchy_IsNotTransportError;

    [Test]
    procedure TlsLibraryError_Create_FormatsLibrariesReasonAndHint;

    [Test]
    procedure LibraryErrors_Hierarchy_ShareLibraryErrorBase;

    [Test]
    procedure CompressionLibraryError_Hierarchy_IsNotTransportError;

    [Test]
    procedure CompressionLibraryError_Create_FormatsLibrariesReasonAndHint;
  end;

implementation

uses
  WebSocket4D.Exceptions;

const
  Libraries       = 'libssl.dll';
  Reason          = 'they cannot be found';
  Hint            = 'Set the folder';
  ExpectedMessage = 'Cannot use TLS library libssl.dll: they cannot be found. Set the folder';
  ZstdLibrary     = 'libzstd.dll';
  ZstdReason      = 'it cannot be loaded';
  ZstdMessage     = 'Cannot use compression library libzstd.dll: it cannot be loaded. Set the folder';

procedure TWsExceptionsTests.TlsLibraryError_Hierarchy_IsWebSocketError;
begin
  const IsWebSocketError = EWebSocketTlsLibraryError.InheritsFrom(EWebSocketError);

  Assert.IsTrue(IsWebSocketError);
end;

procedure TWsExceptionsTests.TlsLibraryError_Hierarchy_IsNotTransportError;
begin
  const IsTransportError = EWebSocketTlsLibraryError.InheritsFrom(EWebSocketTransportError);

  Assert.IsFalse(IsTransportError, 'A retry on EWebSocketTransportError must not catch a missing TLS library');
end;

procedure TWsExceptionsTests.TlsLibraryError_Create_FormatsLibrariesReasonAndHint;
begin
  const Error = EWebSocketTlsLibraryError.Create(Libraries, Reason, Hint);
  try
    Assert.AreEqual(ExpectedMessage, Error.Message);
  finally
    Error.Free;
  end;
end;

procedure TWsExceptionsTests.LibraryErrors_Hierarchy_ShareLibraryErrorBase;
begin
  const IsTlsLibraryError = EWebSocketTlsLibraryError.InheritsFrom(EWebSocketLibraryError);
  const IsCompressionLibraryError = EWebSocketCompressionLibraryError.InheritsFrom(EWebSocketLibraryError);

  Assert.IsTrue(IsTlsLibraryError);
  Assert.IsTrue(IsCompressionLibraryError);
end;

procedure TWsExceptionsTests.CompressionLibraryError_Hierarchy_IsNotTransportError;
begin
  const IsTransportError = EWebSocketCompressionLibraryError.InheritsFrom(EWebSocketTransportError);

  Assert.IsFalse(IsTransportError, 'A retry on EWebSocketTransportError must not catch a missing zstd library');
end;

procedure TWsExceptionsTests.CompressionLibraryError_Create_FormatsLibrariesReasonAndHint;
begin
  const Error = EWebSocketCompressionLibraryError.Create(ZstdLibrary, ZstdReason, Hint);
  try
    Assert.AreEqual(ZstdMessage, Error.Message);
  finally
    Error.Free;
  end;
end;

end.
