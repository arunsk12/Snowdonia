-- =====================================================================================
-- Snowdonia Demo: Batch Parquet ingestion + curated model + API-style table function
-- + metadata visibility + optional task automation
--
-- Data columns expected in Parquet payload:
-- transaction_id, reporting_date, amount, category, script, qty, order_type, price
-- =====================================================================================

-- -----------------------------------------
-- A) Setup: Warehouse + DB + Schemas
-- -----------------------------------------
CREATE OR REPLACE WAREHOUSE DEMO_WH
  WAREHOUSE_SIZE = XSMALL
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

CREATE OR REPLACE DATABASE DEMO_DB;
CREATE OR REPLACE SCHEMA DEMO_DB.RAW;
CREATE OR REPLACE SCHEMA DEMO_DB.CURATED;
CREATE OR REPLACE SCHEMA DEMO_DB.OPS;

USE WAREHOUSE DEMO_WH;

-- -----------------------------------------
-- B) Stage: Parquet landing area
-- -----------------------------------------
-- NOTE: Upload your parquet file to this stage using SnowSQL (terminal), e.g.
--   snowsql -a <account_identifier> -u <user>
--   PUT file:///<path>/csv2parquet.parquet @DEMO_DB.RAW.parquet_stage AUTO_COMPRESS=FALSE;
--   LIST @DEMO_DB.RAW.parquet_stage;
CREATE OR REPLACE STAGE DEMO_DB.RAW.parquet_stage
  FILE_FORMAT = (TYPE = PARQUET);

-- -----------------------------------------
-- C) RAW: schema-flexible landing table (payload as VARIANT)
-- -----------------------------------------
CREATE OR REPLACE TABLE DEMO_DB.RAW.transactions_raw (
  load_ts      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
  src_file     STRING,
  payload      VARIANT,
  payload_hash STRING
);

-- Batch ingest from stage -> RAW
-- IMPORTANT: COPY INTO reads from STAGE only (not from a table SELECT).
COPY INTO DEMO_DB.RAW.transactions_raw (src_file, payload, payload_hash)
FROM (
  SELECT
    METADATA$FILENAME,
    $1,
    SHA2(TO_VARCHAR($1), 256)
  FROM @DEMO_DB.RAW.parquet_stage
)
FILE_FORMAT = (TYPE = PARQUET);

-- Quick peek at RAW payload (demo-friendly)
SELECT src_file, payload
FROM DEMO_DB.RAW.transactions_raw
ORDER BY load_ts DESC
LIMIT 10;

-- -----------------------------------------
-- D) CURATED: typed analytics table
-- -----------------------------------------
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

-- Idempotent merge from RAW -> CURATED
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
  INSERT (transaction_id, reporting_date, amount, category, script, qty, order_type, price,
          src_file, payload_hash, load_ts)
  VALUES (s.transaction_id, s.reporting_date, s.amount, s.category, s.script, s.qty, s.order_type, s.price,
          s.src_file, s.payload_hash, s.load_ts);

-- Validate CURATED
SELECT *
FROM DEMO_DB.CURATED.transactions
ORDER BY reporting_date DESC, transaction_id
LIMIT 50;

-- -----------------------------------------
-- E) Optional: Batch automation with TASK (runs every 5 minutes)
-- -----------------------------------------
CREATE OR REPLACE TASK DEMO_DB.OPS.t_batch_transactions
  WAREHOUSE = DEMO_WH
  SCHEDULE = '5 MINUTE'
AS
BEGIN
  COPY INTO DEMO_DB.RAW.transactions_raw (src_file, payload, payload_hash)
  FROM (
    SELECT METADATA$FILENAME, $1, SHA2(TO_VARCHAR($1), 256)
    FROM @DEMO_DB.RAW.parquet_stage
  )
  FILE_FORMAT = (TYPE = PARQUET);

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
      src_file, payload_hash, load_ts
    FROM DEMO_DB.RAW.transactions_raw
  ) s
  ON t.transaction_id = s.transaction_id
 AND t.reporting_date = s.reporting_date
  WHEN NOT MATCHED THEN
    INSERT (transaction_id, reporting_date, amount, category, script, qty, order_type, price,
            src_file, payload_hash, load_ts)
    VALUES (s.transaction_id, s.reporting_date, s.amount, s.category, s.script, s.qty, s.order_type, s.price,
            s.src_file, s.payload_hash, s.load_ts);
END;

ALTER TASK DEMO_DB.OPS.t_batch_transactions RESUME;

-- -----------------------------------------
-- F) Interactive query (change parameters live)
-- -----------------------------------------
-- These are session variables: tweak and rerun live in front of client.
SET p_from = '2026-01-01';
SET p_to   = '2026-02-01';
SET p_script = 'WMT';
SET p_category = 'equity';

SELECT
  script,
  category,
  COUNT(*) AS trades,
  SUM(IFF(order_type = 'buy', qty, -qty)) AS net_qty,
  SUM(amount) AS total_amount,
  AVG(price) AS avg_price
FROM DEMO_DB.CURATED.transactions
WHERE reporting_date >= $p_from::date
  AND reporting_date <  $p_to::date
  AND ( $p_script   IS NULL OR script   = $p_script )
  AND ( $p_category IS NULL OR category = $p_category )
GROUP BY 1,2
ORDER BY total_amount DESC;

-- -----------------------------------------
-- G) "API-style" interface: Table function (works reliably in your account)
-- -----------------------------------------
CREATE OR REPLACE FUNCTION DEMO_DB.OPS.fn_trade_kpi(
  from_dt    DATE,
  to_dt      DATE,
  p_category STRING,
  p_script   STRING
)
RETURNS TABLE (
  script       STRING,
  category     STRING,
  trades       NUMBER,
  net_qty      NUMBER(18,2),
  total_amount NUMBER(18,2),
  avg_price    NUMBER(18,4)
)
AS
$$
  SELECT
    script,
    category,
    COUNT(*) AS trades,
    SUM(IFF(order_type='buy', qty, -qty)) AS net_qty,
    SUM(amount) AS total_amount,
    AVG(price) AS avg_price
  FROM DEMO_DB.CURATED.transactions
  WHERE reporting_date >= from_dt
    AND reporting_date <  to_dt
    AND (p_category IS NULL OR category = p_category)
    AND (p_script   IS NULL OR script   = p_script)
  GROUP BY 1,2
$$;

-- Correct function call (4 parameters)
SELECT *
FROM TABLE(DEMO_DB.OPS.fn_trade_kpi('2026-01-01'::date, '2026-02-01'::date, 'equity', 'WMT'));

-- -----------------------------------------
-- H) Metadata visibility (client "governance + cost" angle)
-- -----------------------------------------
-- Task execution history
SELECT *
FROM SNOWFLAKE.ACCOUNT_USAGE.TASK_HISTORY
WHERE NAME = 'T_BATCH_TRANSACTIONS'
ORDER BY COMPLETED_TIME DESC;

-- Warehouse scan footprint (last 24h)
SELECT
  warehouse_name,
  SUM(bytes_scanned) / 1e9 AS scanned_gb
FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
WHERE start_time >= DATEADD('hour', -24, CURRENT_TIMESTAMP())
GROUP BY 1
ORDER BY scanned_gb DESC;
