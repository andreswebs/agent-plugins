-- Migration: YYYYMMDDHHMMSS_descriptive_name.sql
-- Description: [What this migration does]
-- Author: [Your Name]
-- Date: YYYY-MM-DD

-- ============================================================================
-- UP MIGRATION
-- ============================================================================

BEGIN;

-- Step 1: Create table
CREATE TABLE IF NOT EXISTS table_name (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  column_name TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Step 2: Add trigger for updated_at
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER set_updated_at
  BEFORE UPDATE ON table_name
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at();

-- Step 3: Add indexes
CREATE INDEX idx_table_column ON table_name(column_name);

-- Step 4: Add foreign keys
ALTER TABLE table_name
  ADD CONSTRAINT fk_table_reference
  FOREIGN KEY (reference_id) REFERENCES other_table(id)
  ON DELETE CASCADE;

-- Step 5: Data migration (if needed)
-- UPDATE table_name SET new_column = old_column;

COMMIT;

-- ============================================================================
-- DOWN MIGRATION
-- ============================================================================

-- BEGIN;
-- DROP TRIGGER IF EXISTS set_updated_at ON table_name;
-- ALTER TABLE table_name DROP CONSTRAINT fk_table_reference;
-- DROP INDEX idx_table_column;
-- DROP TABLE IF EXISTS table_name;
-- COMMIT;

-- ============================================================================
-- VALIDATION
-- ============================================================================

-- Check table exists:
-- SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tablename = 'table_name';

-- Check indexes:
-- SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'table_name';

-- ============================================================================
-- NOTES
-- ============================================================================
-- Estimated time: [X seconds on Y rows]
-- Requires downtime: [Yes/No]
-- Rollback tested: [Yes/No]
