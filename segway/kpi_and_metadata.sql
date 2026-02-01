-- =============================================================================
-- kpi_and_metadata.sql
-- Snowdonia Demo - Interactive queries + API-style table function + metadata views
-- =============================================================================
USE WAREHOUSE DEMO_WH;
USE DATABASE DEMO_DB;

-- -----------------------------------------------------------------------------
-- 1) Interactive dynamic query (change parameters live)
-- -----------------------------------------------------------------------------
SET p_from = '2026-01-01';
SET p_to   = '2026-02-01';
SET p_script = 'WMT';
SET p_category = 'equity';

SELECT
  script,
  category,
  COUNT(*) AS trades,
  SUM(IFF(LOWER(order_type)='buy', qty, -qty)) AS net_qty,
  SUM(amount) AS total_amount,
  AVG(price) AS avg_price
FROM DEMO_DB.CURATED.transactions
WHERE reporting_date >= $p_from::date
  AND reporting_date <  $p_to::date
  AND ( $p_script   IS NULL OR script   = $p_script )
  AND ( $p_category IS NULL OR category = $p_category )
GROUP BY 1,2
ORDER BY total_amount DESC;

-- -----------------------------------------------------------------------------
-- 2) "API-style" contract: TABLE FUNCTION (works reliably across accounts)
-- -----------------------------------------------------------------------------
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
    SUM(IFF(LOWER(order_type)='buy', qty, -qty)) AS net_qty,
    SUM(amount) AS total_amount,
    AVG(price) AS avg_price
  FROM DEMO_DB.CURATED.transactions
  WHERE reporting_date >= from_dt
    AND reporting_date <  to_dt
    AND (p_category IS NULL OR category = p_category)
    AND (p_script   IS NULL OR script   = p_script)
  GROUP BY 1,2
$$;

-- Correct function call (4 params)
SELECT *
FROM TABLE(DEMO_DB.OPS.fn_trade_kpi('2026-01-01'::date, '2026-02-01'::date, 'equity', 'WMT'));

-- -----------------------------------------------------------------------------
-- 3) Metadata / governance "wow" (cost + ops visibility)
-- -----------------------------------------------------------------------------

-- A) If you enabled the task in transform.sql, show its execution history:
SELECT *
FROM SNOWFLAKE.ACCOUNT_USAGE.TASK_HISTORY
WHERE NAME = 'T_BATCH_TRANSACTIONS'
ORDER BY COMPLETED_TIME DESC;

-- B) Top warehouses by scan footprint in last 24 hours (proxy for cost/perf)
SELECT
  warehouse_name,
  SUM(bytes_scanned) / 1e9 AS scanned_gb,
  COUNT(*) AS queries
FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
WHERE start_time >= DATEADD('hour', -24, CURRENT_TIMESTAMP())
GROUP BY 1
ORDER BY scanned_gb DESC;

-- C) Simple data quality checks (quick, demo-friendly)
-- 1) Duplicate business keys?
SELECT
  IFF(COUNT(*) = 0, 'PASS', 'FAIL: duplicates found') AS no_duplicates
FROM (
  SELECT transaction_id, reporting_date, COUNT(*) c
  FROM DEMO_DB.CURATED.transactions
  GROUP BY 1,2
  HAVING COUNT(*) > 1
);

-- 2) Order type domain check
SELECT
  IFF(COUNT(*) = 0, 'PASS', 'FAIL: invalid order_type values') AS order_type_ok
FROM DEMO_DB.CURATED.transactions
WHERE order_type IS NOT NULL
  AND LOWER(order_type) NOT IN ('buy', 'sell');
