using System;
using Snowflake.Data.Client;

namespace SnowflakeDemo
{
    class Program
    {
        static void Main(string[] args)
        {
            // ------------------------------------------------------------------
            // Read Snowflake connection string from environment variable
            // Example:
            // account=xy12345.eu-west-2;
            // user=demo_user;
            // password=********;
            // db=DEMO_DB;
            // schema=CURATED;
            // warehouse=DEMO_WH;
            // role=SYSADMIN
            // ------------------------------------------------------------------
            var connString = Environment.GetEnvironmentVariable("SNOWFLAKE_CONN");

            if (string.IsNullOrWhiteSpace(connString))
            {
                Console.WriteLine("ERROR: Environment variable SNOWFLAKE_CONN is not set.");
                return;
            }

            using var conn = new SnowflakeDbConnection
            {
                ConnectionString = connString
            };

            conn.Open();
            Console.WriteLine("Connected to Snowflake.");

            // ------------------------------------------------------------------
            // Demo parameters (change these to show interactivity)
            // ------------------------------------------------------------------
            var fromDt   = new DateTime(2026, 1, 1);
            var toDt     = new DateTime(2026, 2, 1);
            var category = "equity";
            var script   = "WMT";

            // ------------------------------------------------------------------
            // Call Snowflake TABLE FUNCTION (API-style)
            // ------------------------------------------------------------------
            using var cmd = conn.CreateCommand();
            cmd.CommandText = @"
SELECT *
FROM TABLE(DEMO_DB.OPS.fn_trade_kpi(?, ?, ?, ?));
";

            // IMPORTANT: order matters
            cmd.Parameters.AddWithValue("", fromDt.Date);
            cmd.Parameters.AddWithValue("", toDt.Date);
            cmd.Parameters.AddWithValue("", category);
            cmd.Parameters.AddWithValue("", script);

            using var reader = cmd.ExecuteReader();

            Console.WriteLine();
            Console.WriteLine("script | category | trades | net_qty | total_amount | avg_price");
            Console.WriteLine("---------------------------------------------------------------");

            while (reader.Read())
            {
                Console.WriteLine(
                    $"{reader.GetString(0),-6} | " +
                    $"{reader.GetString(1),-8} | " +
                    $"{reader.GetInt64(2),6} | " +
                    $"{reader.GetDecimal(3),7} | " +
                    $"{reader.GetDecimal(4),12} | " +
                    $"{reader.GetDecimal(5),10}"
                );
            }

            Console.WriteLine();
            Console.WriteLine("Done.");
        }
    }
}
