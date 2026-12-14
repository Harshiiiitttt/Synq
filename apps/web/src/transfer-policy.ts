const MIB = 1024 * 1024;

export const FIXED_CHUNK_BYTES = MIB;
export const MIN_CHUNK_BYTES = MIB / 4;
export const MAX_CHUNK_BYTES = MIB * 4;

export function adaptChunkSize(currentBytes: number, elapsedMs: number): number {
  if (elapsedMs < 125) return Math.min(currentBytes * 2, MAX_CHUNK_BYTES);
  if (elapsedMs > 500) return Math.max(currentBytes / 2, MIN_CHUNK_BYTES);
  return currentBytes;
}
