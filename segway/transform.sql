-- =============================================================================
-- transform.sql
-- Snowdonia Demo - Transform RAW -> CURATED (typed table + idempotent MERGE)
-- =============================================================================
USE WAREHOUSE DEMO_WH;
USE DATABASE DEMO_DB;

-- CURATED analytics table (typed)
CREATE OR REPLACE TABLE DEMO_DB.CURATED.transactions (
  transaction_id STRING,
  reporting_date DATE,
  amount         NUMBER(18,2),
  category       STRING,
  script         STRING,
  qty            NUMBER(18,2),
  order_type     STRING,
  price          NUMBER(18,4),

  src_file       STRING,
  payload_hash   STRING,
  load_ts        TIMESTAMP_NTZ
);

-- Idempotent MERGE from RAW -> CURATED
MERGE INTO DEMO_DB.CURATED.transactions t
USING (
  SELECT
    payload:transaction_id::string AS transaction_id,
    payload:reporting_date::date   AS reporting_date,
    payload:amount::number(18,2)   AS amount,
    payload:category::string       AS category,
    payload:script::string         AS script,
    payload:qty::number(18,2)      AS qty,
    payload:order_type::string     AS order_type,
    payload:price::number(18,4)    AS price,
    src_file,
    payload_hash,
    load_ts
  FROM DEMO_DB.RAW.transactions_raw
) s
ON t.transaction_id = s.transaction_id
AND t.reporting_date = s.reporting_date
WHEN NOT MATCHED THEN
  INSERT (
    transaction_id, reporting_date, amount, category,
    script, qty, order_type, price,
    src_file, payload_hash, load_ts
  )
  VALUES (
    s.transaction_id, s.reporting_date, s.amount, s.category,
    s.script, s.qty, s.order_type, s.price,
    s.src_file, s.payload_hash, s.load_ts
  );

-- Validate CURATED
SELECT *
FROM DEMO_DB.CURATED.transactions
ORDER BY reporting_date DESC, transaction_id
LIMIT 50;

-- Optional: Task automation (commented by default)
-- If you want the "impressive" scheduled batch run, uncomment the block below.
-- ---------------------------------------------------------------------------
-- CREATE OR REPLACE TASK DEMO_DB.OPS.t_batch_transactions
--   WAREHOUSE = DEMO_WH
--   SCHEDULE = '5 MINUTE'
-- AS
-- BEGIN
--   COPY INTO DEMO_DB.RAW.transactions_raw (src_file, payload, payload_hash)
--   FROM (
--     SELECT METADATA$FILENAME, $1, SHA2(TO_VARCHAR($1), 256)
--     FROM @DEMO_DB.RAW.parquet_stage
--   )
--   FILE_FORMAT = (TYPE = PARQUET);
--
--   MERGE INTO DEMO_DB.CURATED.transactions t
--   USING (
--     SELECT
--       payload:transaction_id::string AS transaction_id,
--       payload:reporting_date::date   AS reporting_date,
--       payload:amount::number(18,2)   AS amount,
--       payload:category::string       AS category,
--       payload:script::string         AS script,
--       payload:qty::number(18,2)      AS qty,
--       payload:order_type::string     AS order_type,
--       payload:price::number(18,4)    AS price,
--       src_file, payload_hash, load_ts
--     FROM DEMO_DB.RAW.transactions_raw
--   ) s
--   ON t.transaction_id = s.transaction_id
--  AND t.reporting_date = s.reporting_date
--   WHEN NOT MATCHED THEN
--     INSERT (
--       transaction_id, reporting_date, amount, category, script, qty, order_type, price,
--       src_file, payload_hash, load_ts
--     )
--     VALUES (
--       s.transaction_id, s.reporting_date, s.amount, s.category, s.script, s.qty, s.order_type, s.price,
--       s.src_file, s.payload_hash, s.load_ts
--     );
-- END;
--
-- ALTER TASK DEMO_DB.OPS.t_batch_transactions RESUME;
-- ---------------------------------------------------------------------------
