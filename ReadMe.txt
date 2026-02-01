GRANT USAGE ON DATABASE DEMO_DB TO ROLE SYSADMIN;
GRANT USAGE ON SCHEMA DEMO_DB.OPS TO ROLE SYSADMIN;
GRANT USAGE ON FUNCTION DEMO_DB.OPS.fn_trade_kpi(DATE, DATE, STRING, STRING) TO ROLE SYSADMIN;


SELECT * FROM DEMO_DB.CURATED.transactions;


docker build -t snowflake-demo .


docker run \
  -e SNOWFLAKE_CONN="account=xxx;user=xxx;password=xxx;db=DEMO_DB;schema=CURATED;warehouse=DEMO_WH;role=SYSADMIN" \
  snowflake-demo

