function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null;
}

export function isStoredEntry(value: unknown): value is OTPStorage {
  return (
    isObject(value) &&
    (value.dataType === "EncOTPStorage" ||
      value.dataType === "OTPStorage" ||
      (value.dataType === undefined && typeof value.secret === "string"))
  );
}

export function isOldKey(value: unknown): value is OldKey {
  return (
    isObject(value) &&
    typeof value.enc === "string" &&
    value.enc.length > 0 &&
    typeof value.hash === "string" &&
    value.hash.length > 0
  );
}

export function isKey(value: unknown): value is Key {
  return (
    isObject(value) &&
    value.dataType === "Key" &&
    typeof value.id === "string" &&
    value.id.length > 0 &&
    typeof value.salt === "string" &&
    value.salt.length > 0
  );
}
