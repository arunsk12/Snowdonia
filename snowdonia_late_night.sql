--Setup (warehouse + schemas)
CREATE OR REPLACE WAREHOUSE DEMO_WH
  WAREHOUSE_SIZE = XSMALL
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

CREATE OR REPLACE DATABASE DEMO_DB;
CREATE OR REPLACE SCHEMA DEMO_DB.RAW;
CREATE OR REPLACE SCHEMA DEMO_DB.CURATED;
CREATE OR REPLACE SCHEMA DEMO_DB.OPS;

USE WAREHOUSE DEMO_WH;

--Stage for Parquet:
CREATE OR REPLACE STAGE DEMO_DB.RAW.parquet_stage
  FILE_FORMAT = (TYPE = PARQUET);

  --SnowSQL CLI on laptop to be installed 
snowsql -a WSBLDUN-OU91525 -u ARUNSK12
>
!set variable_substitution=true
PUT file://C:/Arun_Lenovo/Snowdonia/csv2parquet.parquet @DEMO_DB.RAW.parquet_stage AUTO_COMPRESS=FALSE;


--P56sHAtGFPJf4Cg



--Batch run automation with a TASK
--RAW table (schema-flexible)

CREATE OR REPLACE TABLE DEMO_DB.RAW.transactions_raw (
  load_ts      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
  src_file     STRING,
  file_row_num NUMBER,
  payload      VARIANT,
  payload_hash STRING
);

--COPY Parquet → RAW (from stage only)
COPY INTO DEMO_DB.RAW.transactions_raw (src_file, file_row_num, payload, payload_hash)
FROM (
  SELECT
    METADATA$FILENAME,
    METADATA$FILE_ROW_NUMBER,
    $1,
    SHA2(TO_VARCHAR($1), 256)
  FROM @DEMO_DB.RAW.parquet_stage
)
FILE_FORMAT = (TYPE = PARQUET);

--CURATED typed table (your columns)
CREATE OR REPLACE TABLE DEMO_DB.CURATED.transactions (
  transaction_id  STRING,
  reporting_date  DATE,
  amount          NUMBER(18,2),
  category        STRING,
  script          STRING,
  qty             NUMBER(18,2),
  order_type      STRING,
  price           NUMBER(18,4),

  src_file        STRING,
  file_row_num    NUMBER,
  payload_hash    STRING,
  load_ts         TIMESTAMP_NTZ
);

--Transform RAW → CURATED (MERGE, idempotent)
MERGE INTO DEMO_DB.CURATED.transactions t
USING (
  SELECT
    payload:transaction_id::string        AS transaction_id,
    payload:reporting_date::date          AS reporting_date,
    payload:amount::number(18,2)          AS amount,
    payload:category::string              AS category,
    payload:script::string                AS script,
    payload:qty::number(18,2)             AS qty,
    payload:order_type::string            AS order_type,
    payload:price::number(18,4)           AS price,
    src_file,
    file_row_num,
    payload_hash,
    load_ts
  FROM DEMO_DB.RAW.transactions_raw
) s
ON t.transaction_id = s.transaction_id
AND t.reporting_date = s.reporting_date
WHEN NOT MATCHED THEN
  INSERT (transaction_id, reporting_date, amount, category, script, qty, order_type, price,
          src_file, file_row_num, payload_hash, load_ts)
  VALUES (s.transaction_id, s.reporting_date, s.amount, s.category, s.script, s.qty, s.order_type, s.price,
          s.src_file, s.file_row_num, s.payload_hash, s.load_ts);


--Task = “batch run automation”

CREATE OR REPLACE TASK DEMO_DB.OPS.t_batch_ingest_transactions
  WAREHOUSE = DEMO_WH
  SCHEDULE = '5 MINUTE'
AS
BEGIN
  COPY INTO DEMO_DB.RAW.transactions_raw (src_file, file_row_num, payload, payload_hash)
  FROM (
    SELECT METADATA$FILENAME, METADATA$FILE_ROW_NUMBER, $1, SHA2(TO_VARCHAR($1), 256)
    FROM @DEMO_DB.RAW.parquet_stage
  )
  FILE_FORMAT = (TYPE = PARQUET);

  MERGE INTO DEMO_DB.CURATED.transactions t
  USING (
    SELECT
      payload:transaction_id::string  AS transaction_id,
      payload:reporting_date::date    AS reporting_date,
      payload:amount::number(18,2)    AS amount,
      payload:category::string        AS category,
      payload:script::string          AS script,
      payload:qty::number(18,2)       AS qty,
      payload:order_type::string      AS order_type,
      payload:price::number(18,4)     AS price,
      src_file, file_row_num, payload_hash, load_ts
    FROM DEMO_DB.RAW.transactions_raw
  ) s
  ON t.transaction_id = s.transaction_id AND t.reporting_date = s.reporting_date
  WHEN NOT MATCHED THEN
    INSERT (transaction_id, reporting_date, amount, category, script, qty, order_type, price,
            src_file, file_row_num, payload_hash, load_ts)
    VALUES (s.transaction_id, s.reporting_date, s.amount, s.category, s.script, s.qty, s.order_type, s.price,
            s.src_file, s.file_row_num, s.payload_hash, s.load_ts);
END;

ALTER TASK DEMO_DB.OPS.t_batch_ingest_transactions RESUME;


--Interactive dynamic queries (change parameters live)

SET p_from = '2026-01-01';
SET p_to   = '2026-02-01';
SET p_category = 'equity';
SET p_script   = 'WMT';

SELECT
  script,
  category,
  COUNT(*) AS trades,
  SUM(CASE WHEN order_type='buy'  THEN qty ELSE -qty END) AS net_qty,
  SUM(amount) AS total_amount,
  AVG(price)  AS avg_price
FROM DEMO_DB.CURATED.transactions
WHERE reporting_date >= $p_from::date
  AND reporting_date <  $p_to::date
  AND category = $p_category
  AND script = $p_script
GROUP BY 1,2
ORDER BY total_amount DESC;


--Stored procedure wrapper (API-style)

CREATE OR REPLACE PROCEDURE DEMO_DB.OPS.sp_trade_kpi(
  from_dt DATE,
  to_dt   DATE,
  category STRING,
  script   STRING
)
RETURNS TABLE (
  script STRING,
  category STRING,
  trades NUMBER,
  net_qty NUMBER(18,2),
  total_amount NUMBER(18,2),
  avg_price NUMBER(18,4)
)
LANGUAGE SQL
AS
$$
  SELECT
    script,
    category,
    COUNT(*) AS trades,
    SUM(CASE WHEN order_type='buy'  THEN qty ELSE -qty END) AS net_qty,
    SUM(amount) AS total_amount,
    AVG(price)  AS avg_price
  FROM DEMO_DB.CURATED.transactions
  WHERE reporting_date >= :from_dt
    AND reporting_date <  :to_dt
    AND (:category IS NULL OR category = :category)
    AND (:script   IS NULL OR script = :script)
  GROUP BY 1,2
  ORDER BY total_amount DESC
$$;

CALL DEMO_DB.OPS.sp_trade_kpi('2026-01-01'::date, '2026-02-01'::date, 'equity', 'WMT');



--Metadata-driven
--Config-driven ingestion table
CREATE OR REPLACE TABLE DEMO_DB.OPS.ingestion_config (
  dataset_name STRING,
  stage_fqn    STRING,   -- DEMO_DB.RAW.parquet_stage
  enabled      BOOLEAN,
  created_at   TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

INSERT INTO DEMO_DB.OPS.ingestion_config(dataset_name, stage_fqn, enabled)
VALUES ('transactions', 'DEMO_DB.RAW.parquet_stage', TRUE);


--Audit log table
CREATE OR REPLACE TABLE DEMO_DB.OPS.load_audit (
  dataset_name  STRING,
  run_id        STRING,
  started_at    TIMESTAMP_NTZ,
  finished_at   TIMESTAMP_NTZ,
  status        STRING,
  rows_loaded   NUMBER,
  error_message STRING
);

--“Run ingestion” procedure (reads config, logs audit)
CREATE OR REPLACE PROCEDURE DEMO_DB.OPS.sp_run_batch()
RETURNS STRING
LANGUAGE SQL
AS
$$
DECLARE
  v_run_id STRING DEFAULT UUID_STRING();
BEGIN
  INSERT INTO DEMO_DB.OPS.load_audit(dataset_name, run_id, started_at, status)
  SELECT dataset_name, :v_run_id, CURRENT_TIMESTAMP(), 'STARTED'
  FROM DEMO_DB.OPS.ingestion_config WHERE enabled = TRUE;

  BEGIN
    -- demo assumes only "transactions" enabled (easy to extend to loop)
    COPY INTO DEMO_DB.RAW.transactions_raw (src_file, file_row_num, payload, payload_hash)
    FROM (
      SELECT METADATA$FILENAME, METADATA$FILE_ROW_NUMBER, $1, SHA2(TO_VARCHAR($1), 256)
      FROM @DEMO_DB.RAW.parquet_stage
    )
    FILE_FORMAT = (TYPE = PARQUET);

    MERGE INTO DEMO_DB.CURATED.transactions t
    USING (
      SELECT
        payload:transaction_id::string  AS transaction_id,
        payload:reporting_date::date    AS reporting_date,
        payload:amount::number(18,2)    AS amount,
        payload:category::string        AS category,
        payload:script::string          AS script,
        payload:qty::number(18,2)       AS qty,
        payload:order_type::string      AS order_type,
        payload:price::number(18,4)     AS price,
        src_file, file_row_num, payload_hash, load_ts
      FROM DEMO_DB.RAW.transactions_raw
    ) s
    ON t.transaction_id = s.transaction_id AND t.reporting_date = s.reporting_date
    WHEN NOT MATCHED THEN
      INSERT (transaction_id, reporting_date, amount, category, script, qty, order_type, price,
              src_file, file_row_num, payload_hash, load_ts)
      VALUES (s.transaction_id, s.reporting_date, s.amount, s.category, s.script, s.qty, s.order_type, s.price,
              s.src_file, s.file_row_num, s.payload_hash, s.load_ts);

    UPDATE DEMO_DB.OPS.load_audit
    SET finished_at = CURRENT_TIMESTAMP(), status = 'SUCCESS'
    WHERE run_id = :v_run_id AND status = 'STARTED';

  EXCEPTION
    WHEN OTHER THEN
      UPDATE DEMO_DB.OPS.load_audit
      SET finished_at = CURRENT_TIMESTAMP(), status = 'FAILED', error_message = SQLERRM
      WHERE run_id = :v_run_id AND status = 'STARTED';
  END;

  RETURN 'RunId=' || v_run_id;
END;
$$;

CALL DEMO_DB.OPS.sp_run_batch();



--Metadata observability
SELECT * FROM DEMO_DB.OPS.load_audit ORDER BY started_at DESC LIMIT 20;

--Top scanners last 24h (cost/perf proxy)
SELECT
  user_name,
  warehouse_name,
  COUNT(*) AS queries,
  SUM(bytes_scanned)/1e9 AS scanned_gb
FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
WHERE start_time >= DATEADD('day', -1, CURRENT_TIMESTAMP())
GROUP BY 1,2
ORDER BY scanned_gb DESC;


--Minimal C# demo
--Call the stored procedure (cleanest “API style”)
using System;
using Snowflake.Data.Client;

class Program
{
    static void Main()
    {
        var connString = Environment.GetEnvironmentVariable("SNOWFLAKE_CONN");
        using var conn = new SnowflakeDbConnection { ConnectionString = connString };
        conn.Open();

        var fromDt = DateTime.Parse(Environment.GetEnvironmentVariable("P_FROM") ?? "2026-01-01");
        var toDt   = DateTime.Parse(Environment.GetEnvironmentVariable("P_TO") ?? "2026-02-01");
        var category = Environment.GetEnvironmentVariable("P_CATEGORY") ?? "equity";
        var script   = Environment.GetEnvironmentVariable("P_SCRIPT") ?? "WMT";

        using var cmd = conn.CreateCommand();
        cmd.CommandText = "CALL DEMO_DB.OPS.sp_trade_kpi(?, ?, ?, ?);";
        cmd.Parameters.AddWithValue("", fromDt.Date);
        cmd.Parameters.AddWithValue("", toDt.Date);
        cmd.Parameters.AddWithValue("", category);
        cmd.Parameters.AddWithValue("", script);

        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            Console.WriteLine(
                $"{reader.GetString(0)} | {reader.GetString(1)} | " +
                $"trades={reader.GetInt64(2)} | net_qty={reader.GetDecimal(3)} | " +
                $"amount={reader.GetDecimal(4)} | avg_price={reader.GetDecimal(5)}"
            );
        }
    }
}


--ini
account=test_account;user=test_user;password=test_password;db=DEMO_DB;schema=CURATED;warehouse=DEMO_WH;role=admin









