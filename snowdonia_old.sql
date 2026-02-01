CREATE OR REPLACE WAREHOUSE DEMO_WH
  WAREHOUSE_SIZE = XSMALL
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

CREATE OR REPLACE DATABASE DEMO_DB;
CREATE OR REPLACE SCHEMA DEMO_DB.RAW;
CREATE OR REPLACE SCHEMA DEMO_DB.CURATED;
CREATE OR REPLACE SCHEMA DEMO_DB.OPS;

USE WAREHOUSE DEMO_WH;

CREATE OR REPLACE STAGE DEMO_DB.RAW.parquet_stage
  FILE_FORMAT = (TYPE = PARQUET);

snowsql -a WSBLDUN-OU91525 -u ARUNSK12
!set variable_substitution=true
PUT file://C:/Arun_Lenovo/flex-dataflow/data/output/lake/date_2026-01-27-00000-of-00001.parquet @DEMO_DB.RAW.parquet_stage AUTO_COMPRESS=FALSE;

--PUT file://C:/demo/parquet/*.parquet @DEMO_DB.RAW.parquet_stage AUTO_COMPRESS=FALSE;

P56sHAtGFPJf4Cg

CREATE OR REPLACE TABLE DEMO_DB.RAW.events_raw (
  load_ts TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
  src_file STRING,
  payload VARIANT
);





COPY INTO DEMO_DB.RAW.events_raw (src_file, payload)
FROM (
  SELECT METADATA$FILENAME, $1
  FROM @DEMO_DB.RAW.parquet_stage
)
FILE_FORMAT = (TYPE = PARQUET);

CREATE OR REPLACE TABLE DEMO_DB.CURATED.events AS
SELECT
  payload:event_time::timestamp_ntz AS event_time,
  payload:customer_id::string      AS customer_id,
  payload:amount::number(18,2)     AS amount,
  src_file,
  load_ts
FROM DEMO_DB.RAW.events_raw;


-- We need to set some examples for incremental laods


COPY INTO DEMO_DB.CURATED.events (event_time, customer_id, amount, src_file)
FROM (
  SELECT
    $1:event_time::timestamp_ntz,
    $1:customer_id::string,
    $1:amount::number(18,2),
    METADATA$FILENAME
  FROM @DEMO_DB.RAW.parquet_stage
)
FILE_FORMAT = (TYPE = PARQUET);













