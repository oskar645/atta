import { AdMetrics } from './ad-metrics';
import { AdVideoController } from './ad-video.controller';
import { AdSettingsController } from './ad-settings.controller';
import { Module } from '@nestjs/common';

import { FeedAdsController } from './feed-ads.controller';
import { FeedAdsService } from './feed-ads.service';
import { PrismaModule } from '../prisma/prisma.module';
import { AuthModule } from '../auth/auth.module';
import { StorageModule } from '../storage/storage.module';
import { UserBlocksModule } from '../user-blocks/user-blocks.module';

@Module({
  imports: [PrismaModule, AuthModule, StorageModule, UserBlocksModule],
  controllers: [FeedAdsController, AdSettingsController, AdVideoController, AdMetrics],
  providers: [FeedAdsService],
  exports: [FeedAdsService],
})
export class FeedAdsModule {}
