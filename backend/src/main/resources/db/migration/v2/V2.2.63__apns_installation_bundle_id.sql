-- Existing rows were all registered by the release app, which sends no bundle ID.
ALTER TABLE apns_installation
    ADD COLUMN bundle_id VARCHAR(255) NOT NULL DEFAULT 'io.github.shanepark.dutypark';
