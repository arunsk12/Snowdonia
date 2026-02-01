-- =============================================================================
-- ingest.sql
-- Snowdonia Demo - Batch ingest Parquet into RAW (VARIANT payload)
-- =============================================================================
USE WAREHOUSE DEMO_WH;
USE DATABASE DEMO_DB;
USE SCHEMA RAW;

-- RAW landing table (schema-flexible)
CREATE OR REPLACE TABLE DEMO_DB.RAW.transactions_raw (
  load_ts      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
  src_file     STRING,
  payload      VARIANT,
  payload_hash STRING
);

-- Batch ingest from STAGE -> RAW
-- NOTE: COPY INTO must read from a stage (not from a table SELECT).
COPY INTO DEMO_DB.RAW.transactions_raw (src_file, payload, payload_hash)
FROM (
  SELECT
    METADATA$FILENAME,
    $1,
    SHA2(TO_VARCHAR($1), 256)
  FROM @DEMO_DB.RAW.parquet_stage
)
FILE_FORMAT = (TYPE = PARQUET);

-- Quick sanity check
SELECT
  COUNT(*) AS raw_rows,
  MIN(load_ts) AS first_load_ts,
  MAX(load_ts) AS last_load_ts
FROM DEMO_DB.RAW.transactions_raw;

-- Peek at the newest rows (useful for demo narration)
SELECT
  load_ts, src_file, payload
FROM DEMO_DB.RAW.transactions_raw
ORDER BY load_ts DESC
LIMIT 10;
