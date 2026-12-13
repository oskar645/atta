import { execFile } from 'node:child_process';
import type { PrismaService } from '../prisma/prisma.service';
import type { StorageService } from '../storage/storage.service';

let running = 0;

// Best effort. Keep the original URL available while the preview is built.
export async function createFeedThumbnail(
  db: PrismaService, storage: StorageService, photoId: string,
  listingId: string, userId: string, input: Buffer,
) {
  if (running >= 2 || input.length <= 50 * 1024) return;
  running++;
  try {
    const jpeg = await new Promise<Buffer>((resolve, reject) => {
      const job = execFile('ffmpeg', [
        '-v', 'error', '-nostdin', '-protocol_whitelist', 'pipe',
        '-threads', '1', '-f', 'image2pipe', '-i', 'pipe:0',
        '-frames:v', '1', '-map_metadata', '-1', '-filter_threads', '1',
        '-vf', "scale=w='min(460,iw)':h='min(600,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2",
        '-threads', '1', '-c:v', 'mjpeg', '-q:v', '6', '-f', 'image2pipe', 'pipe:1',
      ], { encoding: 'buffer', timeout: 5000, maxBuffer: 80 * 1024 },
      (error, bytes) => error ? reject(error) : resolve(bytes));
      job.stdin?.on('error', reject);
      job.stdin?.end(input);
    });
    if (!jpeg.length || jpeg.length >= input.length) return;
    const preview = await storage.saveUploadedFile({
      category: 'listings', contentType: 'image/jpeg', buffer: jpeg,
      context: {listingId, userId}, originalName: 'preview.jpg',
    });
    const updated = await db.$executeRaw`
      UPDATE listing_photos SET feed_preview_url = ${preview.url}, feed_preview_key = ${preview.key}
      WHERE id = ${photoId}::uuid AND feed_preview_key IS NULL`;
    if (!updated) await storage.deleteStoredFile('listings', preview.key);
  } catch {
    // Older schemas and unavailable codecs retain the existing photo path.
  } finally {
    running--;
  }
}
