CREATE TABLE listing_cleanup_start (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  started_at timestamp NOT NULL DEFAULT (now() AT TIME ZONE 'UTC')
);
INSERT INTO listing_cleanup_start DEFAULT VALUES;
CREATE TABLE listing_file_cleanup (
  storage_key text PRIMARY KEY,
  bucket text NOT NULL,
  public_url text,
  retry_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX listing_cleanup_due ON listing_file_cleanup(retry_at);
CREATE FUNCTION enqueue_listing_photo_cleanup() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' AND NOT EXISTS (
    SELECT 1 FROM listings WHERE id = OLD.listing_id AND status IN ('SOLD','DELETED')
  ) THEN RETURN NULL; END IF;
  IF OLD.storage_key NOT LIKE 'placeholder/%' AND
     (TG_OP = 'DELETE' OR OLD.storage_key IS DISTINCT FROM NEW.storage_key) THEN
    INSERT INTO listing_file_cleanup(storage_key,bucket,public_url) VALUES(OLD.storage_key,OLD.storage_bucket,OLD.public_url)
    ON CONFLICT DO NOTHING;
  END IF;
  IF OLD.feed_preview_key IS NOT NULL AND
     (TG_OP = 'DELETE' OR OLD.feed_preview_key IS DISTINCT FROM NEW.feed_preview_key) THEN
    INSERT INTO listing_file_cleanup(storage_key,bucket) VALUES(OLD.feed_preview_key,OLD.storage_bucket)
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER listing_photo_cleanup AFTER DELETE OR UPDATE OF storage_key,feed_preview_key
ON listing_photos FOR EACH ROW EXECUTE FUNCTION enqueue_listing_photo_cleanup();
