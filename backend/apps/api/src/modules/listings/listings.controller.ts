import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Patch,
  Post,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';

import { CurrentUser } from '../auth/current-user.decorator';
import { AuthenticatedUser } from '../auth/auth.types';
import { JwtAuthGuard } from '../auth/jwt-auth.guard';
import { OptionalJwtAuthGuard } from '../auth/optional-jwt-auth.guard';
import { RateLimitService } from '../rate-limit/rate-limit.service';
import { CreateListingDto } from './dto/create-listing.dto';
import { ArchiveListingDto } from './dto/archive-listing.dto';
import { UpdateListingDto } from './dto/update-listing.dto';
import { IncrementListingViewDto } from './dto/increment-listing-view.dto';
import { RecordSearchAttemptDto } from './dto/record-search-attempt.dto';
import { ListingsService } from './listings.service';
import { resolveListingVideo } from './listing-video';

@Controller('listings')
export class ListingsController {
  constructor(
    private readonly listingsService: ListingsService,
    private readonly rateLimitService: RateLimitService,
  ) {}

  @UseGuards(JwtAuthGuard)
  @Post()
  async create(
    @Req() request: any,
    @CurrentUser() authUser: AuthenticatedUser,
    @Body() dto: CreateListingDto,
  ) {
    await this.rateLimitService.consumeOrThrow(
      `listing:create:${authUser.userId}:${request?.ip?.toString() ?? 'unknown'}`,
      {
        limit: 20,
        windowMs: 60 * 60 * 1000,
      },
    );
    return this.listingsService.create(authUser, dto);
  }

  @Get()
  async findAll(
    @Query('search') search?: string,
    @Query('category') category?: string,
    @Query('city') city?: string,
    @Query('minPrice') minPrice?: string,
    @Query('maxPrice') maxPrice?: string,
    @Query('limit') limit?: string,
    @Query('cursor') cursor?: string,
    @Query('ownerId') ownerId?: string,
    @Query('status') status?: string,
    @Query('publicMode') publicMode?: string,
    @Query('feedMode') feedMode?: string,
    @Query('vipRotation') vipRotation?: string,
    @Query('bumpRotation') bumpRotation?: string,
  ) {
    return this.listingsService.findAll({
      search,
      category,
      city,
      ownerId,
      status,
      publicMode,
      limit: limit == null ? undefined : Number(limit),
      cursor,
      feedMode,
      vipRotation: vipRotation == null ? undefined : Number(vipRotation),
      bumpRotation: bumpRotation == null ? undefined : Number(bumpRotation),
      minPrice: minPrice == null ? undefined : Number(minPrice),
      maxPrice: maxPrice == null ? undefined : Number(maxPrice),
    });
  }

  @Post('search-attempt')
  @UseGuards(OptionalJwtAuthGuard)
  recordSearchAttempt(
    @Body() dto: RecordSearchAttemptDto,
    @CurrentUser() authUser?: AuthenticatedUser,
  ) {
    return this.listingsService.recordSearchAttempt(dto, authUser?.userId);
  }

  @UseGuards(JwtAuthGuard)
  @Post('video/preview')
  resolveVideo(@Body('url') url: string) {
    return resolveListingVideo(url ?? '');
  }

  @Get('vip')
  findVip(
    @Query('limit') limit?: string,
    @Query('cursor') cursor?: string,
    @Query('category') category?: string,
    @Query('search') search?: string,
  ) {
    return this.listingsService.findVipListings({
      limit: limit == null ? undefined : Number(limit),
      cursor,
      category,
      search,
    });
  }

  @Get('map')
  findRealEstateMap(
    @Query('north') north?: string,
    @Query('south') south?: string,
    @Query('east') east?: string,
    @Query('west') west?: string,
    @Query('subcategory') subcategory?: string,
    @Query('city') city?: string,
    @Query('search') search?: string,
    @Query('dealType') dealType?: string,
    @Query('minPrice') minPrice?: string,
    @Query('maxPrice') maxPrice?: string,
    @Query('limit') limit?: string,
  ) {
    return this.listingsService.findRealEstateMap({
      north: Number(north),
      south: Number(south),
      east: Number(east),
      west: Number(west),
      subcategory,
      city,
      search,
      dealType,
      minPrice: minPrice == null ? undefined : Number(minPrice),
      maxPrice: maxPrice == null ? undefined : Number(maxPrice),
      limit: limit == null ? undefined : Number(limit),
    });
  }

  @UseGuards(JwtAuthGuard)
  @Get('my')
  findMy(
    @CurrentUser() authUser: AuthenticatedUser,
    @Query('status') status?: string,
    @Query('limit') limit?: string,
    @Query('cursor') cursor?: string,
  ) {
    return this.listingsService.findMy(authUser, {
      status,
      limit: limit == null ? undefined : Number(limit),
      cursor,
    });
  }

  @UseGuards(OptionalJwtAuthGuard)
  @Get(':id')
  findOne(
    @Param('id') id: string,
    @CurrentUser() authUser?: AuthenticatedUser,
  ) {
    return this.listingsService.findOne(id, authUser);
  }

  @UseGuards(JwtAuthGuard)
  @Post(':id/call-contact')
  async getCallContact(
    @Req() request: any,
    @Param('id') id: string,
    @CurrentUser() authUser: AuthenticatedUser,
  ) {
    await this.rateLimitService.consumeOrThrow(
      `listing:call-contact:${authUser.userId}:${request?.ip?.toString() ?? 'unknown'}`,
      { limit: 60, windowMs: 60 * 60 * 1000 },
    );
    return this.listingsService.getCallContact(id, authUser);
  }

  @UseGuards(JwtAuthGuard)
  @Post('owner/:ownerId/call-contact')
  async getOwnerCallContact(
    @Req() request: any,
    @Param('ownerId') ownerId: string,
    @CurrentUser() authUser: AuthenticatedUser,
  ) {
    await this.rateLimitService.consumeOrThrow(
      `listing:owner-call-contact:${authUser.userId}:${request?.ip?.toString() ?? 'unknown'}`,
      { limit: 60, windowMs: 60 * 60 * 1000 },
    );
    return this.listingsService.getOwnerCallContact(ownerId, authUser);
  }

  @UseGuards(JwtAuthGuard)
  @Delete(':id/draft')
  discardDraft(@Param('id') id: string, @CurrentUser() user: AuthenticatedUser) {
    return this.listingsService.discardDraft(id, user);
  }

  @UseGuards(JwtAuthGuard)
  @Post(':id/draft-touch')
  touchDraft(@Param('id') id: string, @CurrentUser() user: AuthenticatedUser) {
    return this.listingsService.touchDraft(id, user);
  }

  @UseGuards(JwtAuthGuard)
  @Patch(':id')
  update(
    @Param('id') id: string,
    @CurrentUser() authUser: AuthenticatedUser,
    @Body() dto: UpdateListingDto,
  ) {
    return this.listingsService.update(id, authUser, dto);
  }

  @UseGuards(JwtAuthGuard)
  @Post(':id/archive')
  archive(
    @Param('id') id: string,
    @CurrentUser() authUser: AuthenticatedUser,
    @Body() dto: ArchiveListingDto,
  ) {
    return this.listingsService.archive(id, authUser, dto);
  }

  @UseGuards(JwtAuthGuard)
  @Post(':id/resubmit')
  resubmit(
    @Param('id') id: string,
    @CurrentUser() authUser: AuthenticatedUser,
  ) {
    return this.listingsService.resubmit(id, authUser);
  }

  @Post(':id/views')
  @UseGuards(OptionalJwtAuthGuard)
  incrementView(
    @Param('id') id: string,
    @CurrentUser() authUser?: AuthenticatedUser,
    @Body() dto?: IncrementListingViewDto,
  ) {
    return this.listingsService.incrementView(id, authUser, dto);
  }

  @Post(':id/view')
  @UseGuards(OptionalJwtAuthGuard)
  incrementViewAlias(
    @Param('id') id: string,
    @CurrentUser() authUser?: AuthenticatedUser,
    @Body() dto?: IncrementListingViewDto,
  ) {
    return this.listingsService.incrementView(id, authUser, dto);
  }

  @UseGuards(JwtAuthGuard)
  @Delete(':id')
  remove(
    @Param('id') id: string,
    @CurrentUser() authUser: AuthenticatedUser,
  ) {
    return this.listingsService.remove(id, authUser);
  }
}
