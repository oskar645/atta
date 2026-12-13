import { BadRequestException, Controller, Get, Param, ParseUUIDPipe, Post, ServiceUnavailableException, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { execFile } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { JwtAuthGuard } from '../auth/jwt-auth.guard';
import { AdminGuard } from '../auth/admin.guard';
import { RedisService } from '../redis/redis.service';
import { PrismaService } from '../prisma/prisma.service';
import { StorageService } from '../storage/storage.service';
import { UploadedImageFile } from '../storage/uploaded-image-file.type';

const run = promisify(execFile);
const limit = Math.min(5, Math.max(1, Number(process.env.AD_VIDEO_MB) || 4))*1024*1024;

@UseGuards(JwtAuthGuard, AdminGuard)
@Controller('admin/advertising/video')
export class AdVideoController {
  constructor(private storage: StorageService, private redis: RedisService, private db: PrismaService) {}
  private busy = false;

  @Post()
  @UseInterceptors(FileInterceptor('file', {limits: {fileSize: 20*1024*1024, files: 1, fields: 0}}))
  async enqueue(@UploadedFile() file: UploadedImageFile) {
    if (this.busy) throw new ServiceUnavailableException();
    if (file?.mimetype !== 'video/mp4' || file.buffer.toString('ascii',4,8) !== 'ftyp')
      throw new BadRequestException();
    this.busy = true;
    const id = randomUUID();
    try {
      await this.redis.setWithTtl('ad-job:'+id, '{}', 600);
    } catch {
      this.busy = false;
      throw new ServiceUnavailableException();
    }
    setImmediate(() => {
      void this.prepare(file.buffer)
        .then(cover => this.redis.setWithTtl('ad-job:'+id, JSON.stringify({cover}), 600))
        .catch(() => this.redis.setWithTtl('ad-job:'+id, '{"failed":true}', 600))
        .catch(() => undefined)
        .finally(() => {this.busy = false;});
    });
    return {id};
  }

  @Get(':id')
  async status(@Param('id', ParseUUIDPipe) id: string) {
    return JSON.parse(await this.redis.get('ad-job:'+id) ?? '{"failed":true}');
  }

  private async prepare(bytes: Buffer) {
    const dir = await mkdtemp(join(tmpdir(),'atta-ad-'));
    const opts = {cwd: dir, timeout: 45000, killSignal: 'SIGKILL' as const, maxBuffer: 65536};
    const input = ['-v','error','-protocol_whitelist','file','-f','mov','-i','input.mp4'];
    try {
      await writeFile(join(dir,'input.mp4'),bytes);
      const probe = await run('ffprobe',[...input,'-select_streams','v:0','-show_entries',
        'stream=width,height,duration,codec_name:format=duration','-of','json'],opts);
      const meta = JSON.parse(probe.stdout);
      const video = meta.streams?.[0];
      if (video?.codec_name !== 'h264' || !(video.width*video.height <= 4096*2160) ||
          !(meta.format.duration > 0 && meta.format.duration <= 15 && video.duration <= 15))
        throw new Error('Unsupported clip');
      await run('ffmpeg',['-nostdin','-threads','1',...input,'-map','0:v:0','-an','-map_metadata','-1',
        '-vf','fps=24,scale=1450:500:force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1',
        '-c:v','libx264','-threads','1','-preset','veryfast','-pix_fmt','yuv420p','-b:v','1300k',
        '-t','15','-movflags','+faststart','out.mp4'],opts);
      if ((await stat(join(dir,'out.mp4'))).size > limit) throw new Error('Clip too large');
      await run('ffmpeg',['-nostdin','-v','error','-i','out.mp4','-frames:v','1','cover.jpg'],opts);
      const cover = await this.storage.saveUploadedFile({category:'feed-ads',contentType:'image/jpeg',
        buffer:await readFile(join(dir,'cover.jpg'))});
      const clip = await this.storage.saveUploadedFile({category:'videos',contentType:'video/mp4',
        buffer:await readFile(join(dir,'out.mp4'))});
      await this.db.$executeRaw`INSERT INTO ad_videos (cover,url) VALUES (${cover.url},${clip.url})`;
      return cover.url;
    } finally {
      await rm(dir,{recursive:true,force:true});
    }
  }
}
