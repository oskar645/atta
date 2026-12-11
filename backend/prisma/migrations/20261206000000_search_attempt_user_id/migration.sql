ALTER TABLE "search_attempts" ADD COLUMN "user_id" UUID;
ALTER TABLE "zero_result_searches" ADD COLUMN "user_id" UUID;
ALTER TABLE "search_attempts" ADD COLUMN "identity_recorded" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "zero_result_searches" ADD COLUMN "identity_recorded" BOOLEAN NOT NULL DEFAULT false;
