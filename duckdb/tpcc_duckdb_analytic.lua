-- Copyright (c) 2026-present, Marco Tusa.

-- This program is free software; you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation; either version 2 of the License, or
-- (at your option) any later version.

-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.

-- -----------------------------------------------------------------------------
-- Analytic queries during the TPC-C run (DUCKDB_SE, 2026-12-02).
--
-- With --analytic_threads=N the last N sysbench threads run these queries
-- instead of TPC-C transactions: autocommit=1, use_secondary_engine =
-- --analytic_mode (ON as in production, FORCED, or OFF for an InnoDB
-- baseline), and no wait for the applier (duckdb_offload_wait_applied =
-- OFF): an analytic query reads the copy as applied so far, the newest
-- commits may still be queued in the binlog applier. The lag each query met
-- is measured.
--
-- The queries are adapted from the CH-benCHmark (Cole et al., "The mixed
-- workload CH-benCHmark", DBTest 2011): the ones that use only the TPC-C
-- tables (Q1, Q3, Q4, Q6, Q12, Q13, Q14, Q17, Q18, Q19, Q22), with dates
-- set for this data set, plus a stock level over all warehouses.
-- -----------------------------------------------------------------------------

function analytic_queries(t)
   return {
      {"CH-Q1", string.format([[SELECT ol_number, SUM(ol_quantity) AS sum_qty, SUM(ol_amount) AS sum_amount,
        AVG(ol_quantity) AS avg_qty, AVG(ol_amount) AS avg_amount, COUNT(*) AS count_order
        FROM order_line%d WHERE ol_delivery_d > '2000-01-01 00:00:00'
        GROUP BY ol_number ORDER BY ol_number]], t)},
      {"CH-Q3", string.format([[SELECT ol_o_id, ol_w_id, ol_d_id, SUM(ol_amount) AS revenue, o_entry_d
        FROM customer%d, new_orders%d, orders%d, order_line%d
        WHERE c_state LIKE 'A%%' AND c_id = o_c_id AND c_w_id = o_w_id AND c_d_id = o_d_id
          AND no_w_id = o_w_id AND no_d_id = o_d_id AND no_o_id = o_id
          AND ol_w_id = o_w_id AND ol_d_id = o_d_id AND ol_o_id = o_id
          AND o_entry_d > '2000-01-01 00:00:00'
        GROUP BY ol_o_id, ol_w_id, ol_d_id, o_entry_d
        ORDER BY revenue DESC, o_entry_d LIMIT 20]], t, t, t, t)},
      {"CH-Q4", string.format([[SELECT o_ol_cnt, COUNT(*) AS order_count FROM orders%d
        WHERE o_entry_d >= '2000-01-01 00:00:00'
          AND EXISTS (SELECT 1 FROM order_line%d WHERE o_id = ol_o_id AND o_w_id = ol_w_id
                        AND o_d_id = ol_d_id AND ol_delivery_d >= o_entry_d)
        GROUP BY o_ol_cnt ORDER BY o_ol_cnt]], t, t)},
      {"CH-Q6", string.format([[SELECT SUM(ol_amount) AS revenue FROM order_line%d
        WHERE ol_delivery_d >= '2000-01-01 00:00:00' AND ol_quantity BETWEEN 1 AND 100000]], t)},
      {"CH-Q12", string.format([[SELECT o_ol_cnt,
        SUM(CASE WHEN o_carrier_id = 1 OR o_carrier_id = 2 THEN 1 ELSE 0 END) AS high_line_count,
        SUM(CASE WHEN o_carrier_id <> 1 AND o_carrier_id <> 2 THEN 1 ELSE 0 END) AS low_line_count
        FROM orders%d, order_line%d
        WHERE ol_w_id = o_w_id AND ol_d_id = o_d_id AND ol_o_id = o_id AND o_entry_d <= ol_delivery_d
        GROUP BY o_ol_cnt ORDER BY o_ol_cnt]], t, t)},
      {"CH-Q13", string.format([[SELECT c_count, COUNT(*) AS custdist FROM
        (SELECT c_id, COUNT(o_id) AS c_count FROM customer%d LEFT OUTER JOIN orders%d
           ON (c_w_id = o_w_id AND c_d_id = o_d_id AND c_id = o_c_id AND o_carrier_id > 8)
         GROUP BY c_id) AS c_orders
        GROUP BY c_count ORDER BY custdist DESC, c_count DESC]], t, t)},
      {"CH-Q14", string.format([[SELECT 100.00 * SUM(CASE WHEN i_data LIKE 'PR%%' THEN ol_amount ELSE 0 END)
          / (1 + SUM(ol_amount)) AS promo_revenue
        FROM order_line%d, item%d WHERE ol_i_id = i_id AND ol_delivery_d >= '2000-01-01 00:00:00']], t, t)},
      {"CH-Q17", string.format([[SELECT SUM(ol_amount) / 2.0 AS avg_yearly
        FROM order_line%d, (SELECT i_id, AVG(ol_quantity) AS a FROM item%d, order_line%d
                            WHERE i_data LIKE '%%b' AND ol_i_id = i_id GROUP BY i_id) t
        WHERE ol_i_id = t.i_id AND ol_quantity < t.a]], t, t, t)},
      {"CH-Q18", string.format([[SELECT c_last, c_id, o_id, o_entry_d, o_ol_cnt, SUM(ol_amount) AS amount
        FROM customer%d, orders%d, order_line%d
        WHERE c_id = o_c_id AND c_w_id = o_w_id AND c_d_id = o_d_id
          AND ol_w_id = o_w_id AND ol_d_id = o_d_id AND ol_o_id = o_id
        GROUP BY o_id, o_w_id, o_d_id, c_id, c_last, o_entry_d, o_ol_cnt
        HAVING SUM(ol_amount) > 200 ORDER BY amount DESC, o_entry_d LIMIT 20]], t, t, t)},
      {"CH-Q19", string.format([[SELECT SUM(ol_amount) AS revenue FROM order_line%d, item%d
        WHERE ol_i_id = i_id AND (
             (i_data LIKE '%%a' AND ol_quantity BETWEEN 1 AND 10 AND i_price BETWEEN 1 AND 400000 AND ol_w_id IN (1, 2, 3))
          OR (i_data LIKE '%%b' AND ol_quantity BETWEEN 1 AND 10 AND i_price BETWEEN 1 AND 400000 AND ol_w_id IN (1, 2, 4))
          OR (i_data LIKE '%%c' AND ol_quantity BETWEEN 1 AND 10 AND i_price BETWEEN 1 AND 400000 AND ol_w_id IN (1, 5, 3)))]], t, t)},
      {"CH-Q22", string.format([[SELECT SUBSTRING(c_state, 1, 1) AS country, COUNT(*) AS numcust, SUM(c_balance) AS totacctbal
        FROM customer%d
        WHERE SUBSTRING(c_phone, 1, 1) IN ('1', '2', '3', '4', '5', '6', '7')
          AND c_balance > (SELECT AVG(c_balance) FROM customer%d WHERE c_balance > 0.00
                             AND SUBSTRING(c_phone, 1, 1) IN ('1', '2', '3', '4', '5', '6', '7'))
          AND NOT EXISTS (SELECT 1 FROM orders%d WHERE o_c_id = c_id AND o_w_id = c_w_id
                            AND o_d_id = c_d_id AND o_entry_d > '2030-01-01 00:00:00')
        GROUP BY SUBSTRING(c_state, 1, 1) ORDER BY SUBSTRING(c_state, 1, 1)]], t, t, t)},
      {"stock level, all warehouses", string.format([[SELECT ol_w_id, COUNT(DISTINCT s_i_id) AS low_stock
        FROM order_line%d, stock%d
        WHERE ol_i_id = s_i_id AND ol_w_id = s_w_id AND s_quantity < 20
        GROUP BY ol_w_id ORDER BY ol_w_id]], t, t)},
   }
end

-- A monotonic clock in seconds (ffi; sysbench may already declare timespec).
pcall(ffi.cdef, [[
struct duckdb_tpcc_timespec { long tv_sec; long tv_nsec; };
int clock_gettime(int clk_id, struct duckdb_tpcc_timespec *tp);
]])
local clock_ts = ffi.new("struct duckdb_tpcc_timespec")
local function now()
   ffi.C.clock_gettime(1, clock_ts)  -- CLOCK_MONOTONIC
   return tonumber(clock_ts.tv_sec) + tonumber(clock_ts.tv_nsec) / 1e9
end

-- Per thread: statistics per query name.
local stats = {}
local lag = {n = 0, sum = 0, max = 0}

function analytic_thread()
   local n = tonumber(sysbench.opt.analytic_threads) or 0
   return n > 0 and sysbench.tid >= sysbench.opt.threads - n
end

function analytic_init()
   con:query("SET SESSION autocommit = 1")
   -- Without --duckdb the server may have no DuckDB plugin (a baseline on
   -- plain MySQL / Percona Server): no DuckDB setting is touched.
   if not duckdb_on() then
      return
   end
   con:query("SET SESSION use_secondary_engine = " .. sysbench.opt.analytic_mode)
   -- No wait for the applier: the newest commits may still be queued.
   con:query("SET SESSION duckdb_offload_wait_applied = " ..
             (sysbench.opt.analytic_wait_applied == "on" and "ON" or "OFF"))
end

local function session_offloads()
   local _, v = con:query_row("SHOW SESSION STATUS LIKE 'Secondary_engine_execution_count'")
   return tonumber(v) or 0
end

-- The applier lag in seconds (0 without DuckDB).
local function applier_lag()
   if not duckdb_on() then
      return 0
   end
   local _, l = con:query_row("SHOW GLOBAL STATUS LIKE 'duckdb_apply_lag_seconds'")
   return tonumber(l) or 0
end

function analytic_event()
   local t = sysbench.rand.uniform(1, sysbench.opt.tables)
   local list = analytic_queries(t)
   local q = list[sysbench.rand.uniform(1, #list)]
   -- The applier lag this query meets (seconds behind the binary log).
   local l = applier_lag()
   lag.n = lag.n + 1
   lag.sum = lag.sum + l
   if l > lag.max then lag.max = l end

   local s = stats[q[1]]
   if s == nil then
      s = {runs = 0, offloaded = 0, errors = 0, time = 0}
      stats[q[1]] = s
   end
   local before = session_offloads()
   local start = now()
   local ok, err = pcall(function() con:query(q[2]) end)
   local elapsed = now() - start
   s.runs = s.runs + 1
   s.time = s.time + elapsed
   if not ok then
      s.errors = s.errors + 1
      s.why = "error: " .. (type(err) == "table" and tostring(err.sql_errmsg or err.errmsg or "?") or tostring(err))
   elseif session_offloads() > before then
      s.offloaded = s.offloaded + 1
   elseif duckdb_on() and sysbench.opt.analytic_mode ~= "OFF" then
      -- On InnoDB: refused by the plugin (the last refusal of the server,
      -- usually this query's), or below the offload thresholds.
      local _, r = con:query_row("SHOW GLOBAL STATUS LIKE 'duckdb_offload_last_refusal'")
      s.why = "on InnoDB; last refusal: " .. tostring(r)
   end
end

function analytic_done()
   local names = {}
   for name in pairs(stats) do names[#names + 1] = name end
   table.sort(names)
   local lines = {string.format(
      "analytic thread %d (use_secondary_engine = %s): applier lag met by its queries: average %.1f s, max %d s",
      sysbench.tid, duckdb_on() and sysbench.opt.analytic_mode or "no DuckDB",
      lag.n > 0 and lag.sum / lag.n or 0, lag.max)}
   for _, name in ipairs(names) do
      local s = stats[name]
      lines[#lines + 1] = string.format("  %-28s runs %4d  in DuckDB %4d  errors %3d  avg %.3f s",
                                        name, s.runs, s.offloaded, s.errors, s.time / s.runs)
      if s.why ~= nil and s.offloaded < s.runs then
         lines[#lines + 1] = "      " .. s.why:sub(1, 200)
      end
   end
   print(table.concat(lines, "\n"))
end
