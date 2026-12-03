unit WebSocket4D.Zstd.Types;

interface

type
  // Layouts and signatures mirror zstd.h (1.4.0 or later): size_t is NativeUInt, enums are int.
  TWsZstdInBuffer = record
    Source: Pointer;
    Size: NativeUInt;
    Position: NativeUInt;
  end;
  PWsZstdInBuffer = ^TWsZstdInBuffer;

  TWsZstdOutBuffer = record
    Destination: Pointer;
    Size: NativeUInt;
    Position: NativeUInt;
  end;
  PWsZstdOutBuffer = ^TWsZstdOutBuffer;

  PWsZstdDContext = type Pointer;

  TWsZstdResetDirective = record
  public const
    SessionOnly = 1;
  end;

  TWsZstdDParameter = record
  public const
    WindowLogMax = 100;
  end;

  TWsZstdErrorCode = record
  public const
    FrameWindowTooLarge = 16;
  end;

  /// Bounds for ZSTD_d_windowLogMax. A frame header declares its window and the streaming decoder
  /// allocates it before the first byte is decoded, so the limit caps memory per connection.
  TWsZstdWindowLog = record
  public const
    // zstd.h: ZSTD_WINDOWLOG_ABSOLUTEMIN and ZSTD_WINDOWLOG_MAX_64 / ZSTD_WINDOWLOG_MAX_32.
    Lowest = 10;
    {$IFDEF CPU64BITS}
    Highest = 31;
    {$ELSE}
    Highest = 30;
    {$ENDIF}
    // RFC 8878 3.1.1.1.2 recommends that decoders support windows up to 8 MB; zstd's own
    // default (ZSTD_WINDOWLOG_LIMIT_DEFAULT) is 27, 128 MB.
    DefaultLimit = 23;
  end;

  TWsZstdVersionNumber = function: Cardinal; cdecl;
  TWsZstdCreateDContext = function: PWsZstdDContext; cdecl;
  TWsZstdFreeDContext = function(const Context: PWsZstdDContext): NativeUInt; cdecl;
  TWsZstdResetDContext = function(const Context: PWsZstdDContext; const Directive: Integer): NativeUInt; cdecl;
  TWsZstdDecompressStream = function(const Context: PWsZstdDContext; const Output: PWsZstdOutBuffer; const Input: PWsZstdInBuffer): NativeUInt; cdecl;
  TWsZstdDContextSetParameter = function(const Context: PWsZstdDContext; const Parameter: Integer; const Value: Integer): NativeUInt; cdecl;
  TWsZstdIsError = function(const Code: NativeUInt): Cardinal; cdecl;
  TWsZstdGetErrorCode = function(const Code: NativeUInt): Integer; cdecl;
  TWsZstdGetErrorName = function(const Code: NativeUInt): PAnsiChar; cdecl;

implementation

end.
