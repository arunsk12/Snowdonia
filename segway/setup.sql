-- =============================================================================
-- setup.sql
-- Snowdonia Demo - Setup (Warehouse, DB, Schemas, Stage)
-- =============================================================================

-- Warehouse (small + auto-suspend for demos)
CREATE OR REPLACE WAREHOUSE DEMO_WH
  WAREHOUSE_SIZE = XSMALL
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

-- Database + schemas
CREATE OR REPLACE DATABASE DEMO_DB;
CREATE OR REPLACE SCHEMA DEMO_DB.RAW;
CREATE OR REPLACE SCHEMA DEMO_DB.CURATED;
CREATE OR REPLACE SCHEMA DEMO_DB.OPS;

USE WAREHOUSE DEMO_WH;

-- Stage for Parquet files
-- Upload parquet using SnowSQL (terminal), e.g.
--   PUT file:///<path>/csv2parquet.parquet @DEMO_DB.RAW.parquet_stage AUTO_COMPRESS=FALSE;
--   LIST @DEMO_DB.RAW.parquet_stage;
CREATE OR REPLACE STAGE DEMO_DB.RAW.parquet_stage
  FILE_FORMAT = (TYPE = PARQUET);
