unit WebSocket4D.ClosePayload;

{$POINTERMATH ON}

interface

uses
  System.SysUtils;

type
  /// RFC 6455 5.5.1 Close frame body: 2-byte status code followed by a UTF-8 reason.
  TWsClosePayload = record
  private
    class function CharacterBoundary(const Bytes: TBytes; const MaxLen: Integer): Integer; static;

  public
    Code: Word;
    Reason: string;

    class function Decode(const Bytes: PByte; const Len: Integer): TWsClosePayload; static;
    class function Encode(const Code: Word; const Reason: string): TBytes; static;
  end;

implementation

uses
  System.Math,
  WebSocket4D.Types,
  WebSocket4D.Exceptions,
  WebSocket4D.Utf8;

const
  CloseTooShortMessage  = 'Close frame payload of 1 byte';
  BadCloseCodeMessage   = 'Invalid close code %d';
  BadCloseReasonMessage = 'Close reason is not valid UTF-8';
  CloseCodeLen          = 2;

{ TWsClosePayload }

class function TWsClosePayload.Decode(const Bytes: PByte; const Len: Integer): TWsClosePayload;
begin
  Result.Code   := TWsCloseCode.NoStatus;
  Result.Reason := '';
  const IsEmpty = (Len = 0);
  if IsEmpty then
    Exit;
  const IsTooShort = (Len < CloseCodeLen);
  if IsTooShort then
    raise EWebSocketProtocolError.Create(TWsCloseCode.ProtocolError, CloseTooShortMessage);

  Result.Code := (Word(Bytes[0]) shl 8) or Bytes[1];
  const IsValidCode = TWsCloseCode.IsValidOnWire(Result.Code);
  if not IsValidCode then
    raise EWebSocketProtocolError.CreateFmt(TWsCloseCode.ProtocolError, BadCloseCodeMessage, [Result.Code]);

  const ReasonText = Bytes + CloseCodeLen;
  const ReasonLen = Len - CloseCodeLen;
  const IsValidReason = TWsUtf8.IsValid(ReasonText, ReasonLen);
  if not IsValidReason then
    raise EWebSocketProtocolError.Create(TWsCloseCode.InvalidPayload, BadCloseReasonMessage);

  Result.Reason := TWsUtf8.Decode(ReasonText, ReasonLen);
end;

class function TWsClosePayload.CharacterBoundary(const Bytes: TBytes; const MaxLen: Integer): Integer;
begin
  Result := Min(Length(Bytes), MaxLen);
  const IsTruncated = (Result < Length(Bytes));
  if not IsTruncated then
    Exit;

  // Never cut inside a UTF-8 sequence: back up while the first dropped byte is a continuation byte.
  while (Result > 0) and ((Bytes[Result] and $C0) = $80) do
  begin
    Dec(Result);
  end;
end;

class function TWsClosePayload.Encode(const Code: Word; const Reason: string): TBytes;
begin
  const ReasonBytes = TEncoding.UTF8.GetBytes(Reason);
  const MaxReasonLen = TWsLimits.MaxControlPayload - CloseCodeLen;
  const ReasonLen = CharacterBoundary(ReasonBytes, MaxReasonLen);
  SetLength(Result, CloseCodeLen + ReasonLen);
  Result[0] := Byte(Code shr 8);
  Result[1] := Byte(Code);
  const HasReason = (ReasonLen > 0);
  if HasReason then
  begin
    Move(ReasonBytes[0], Result[CloseCodeLen], ReasonLen);
  end;
end;

end.
