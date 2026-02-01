-- =====================================================================================
-- Snowdonia Tests: fail-fast checks for demo correctness
-- Run after ingestion + merge.
-- =====================================================================================

-- 1) RAW should not be empty
SELECT
  IFF(COUNT(*) > 0, 'PASS', 'FAIL: RAW is empty') AS raw_non_empty
FROM DEMO_DB.RAW.transactions_raw;

-- 2) CURATED should not be empty
SELECT
  IFF(COUNT(*) > 0, 'PASS', 'FAIL: CURATED is empty') AS curated_non_empty
FROM DEMO_DB.CURATED.transactions;

-- 3) Required columns present in CURATED
-- (This is a lightweight metadata check)
SELECT
  column_name
FROM DEMO_DB.INFORMATION_SCHEMA.COLUMNS
WHERE table_schema = 'CURATED'
  AND table_name = 'TRANSACTIONS'
ORDER BY ordinal_position;

-- 4) No duplicate business keys (transaction_id + reporting_date)
SELECT
  IFF(COUNT(*) = 0, 'PASS', 'FAIL: duplicates found') AS no_duplicates
FROM (
  SELECT transaction_id, reporting_date, COUNT(*) c
  FROM DEMO_DB.CURATED.transactions
  GROUP BY 1,2
  HAVING COUNT(*) > 1
);

-- 5) order_type domain check (only buy/sell)
SELECT
  IFF(COUNT(*) = 0, 'PASS', 'FAIL: invalid order_type values') AS order_type_domain_ok
FROM DEMO_DB.CURATED.transactions
WHERE order_type IS NOT NULL
  AND LOWER(order_type) NOT IN ('buy', 'sell');

-- 6) Numeric sanity: qty and price should be >= 0 (tweak if shorts allowed)
SELECT
  IFF(COUNT(*) = 0, 'PASS', 'FAIL: negative qty/price found') AS numeric_sanity_ok
FROM DEMO_DB.CURATED.transactions
WHERE qty < 0 OR price < 0;

-- 7) Basic KPI function returns rows for known script/category/date window (demo expectation)
SELECT
  IFF(COUNT(*) > 0, 'PASS', 'WARN: KPI returned no rows (check filters/data)') AS fn_returns_data
FROM TABLE(DEMO_DB.OPS.fn_trade_kpi('2026-01-01'::date, '2026-02-01'::date, 'equity', 'WMT'));
