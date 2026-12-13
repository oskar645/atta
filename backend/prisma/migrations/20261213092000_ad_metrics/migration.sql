CREATE TABLE ad_daily (
  day DATE NOT NULL,
  source TEXT NOT NULL,
  placement TEXT NOT NULL,
  platform TEXT NOT NULL,
  unit TEXT NOT NULL,
  metrics JSONB NOT NULL,
  updated TIMESTAMPTZ(3) NOT NULL DEFAULT now(),
  PRIMARY KEY(day, source, placement, platform, unit)
);
CREATE TABLE ad_receipts (
  id UUID PRIMARY KEY,
  created TIMESTAMPTZ(3) NOT NULL DEFAULT now()
);
CREATE INDEX ad_receipts_created_idx ON ad_receipts(created);
