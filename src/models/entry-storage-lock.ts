export function withEntryStorageLock<T>(
  operation: () => Promise<T>
): Promise<T> {
  return typeof navigator !== "undefined" && navigator.locks
    ? navigator.locks.request("jotp-entry-storage", operation)
    : operation();
}
