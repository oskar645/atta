import { IsIn, IsInt, IsOptional, IsString, Max, Min } from 'class-validator';
import { Type } from 'class-transformer';

const listingStatuses = [
  'pending',
  'approved',
  'rejected',
  'sold',
  'deleted',
  'archived',
  'all',
  'recent',
] as const;

const listingPeriods = ['today', '7d', 'month', 'all'] as const;

export class ListAdminListingsDto {
  @IsOptional()
  @IsString()
  @IsIn(listingStatuses)
  status?: (typeof listingStatuses)[number];

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(100)
  @Type(() => Number)
  limit?: number;

  @IsOptional()
  @IsString()
  cursor?: string;

  @IsOptional()
  @IsString()
  @IsIn(listingPeriods)
  period?: (typeof listingPeriods)[number];

  @IsOptional()
  @IsString()
  search?: string;
}
