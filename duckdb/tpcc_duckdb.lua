#!/usr/bin/env sysbench

-- This program is free software; you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation; either version 2 of the License, or
-- (at your option) any later version.

-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.

-- You should have received a copy of the GNU General Public License
-- along with this program; if not, write to the Free Software
-- Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA

-- ----------------------------------------------------------------------
-- TPCC-like workload
--
-- DuckDB secondary engine version (DUCKDB_SE, 2026-12-02), Copyright (c)
-- 2026-present, Marco Tusa: see README.md in this directory.
-- ----------------------------------------------------------------------

require("tpcc_duckdb_common")
require("tpcc_duckdb_run")
require("tpcc_duckdb_check")
require("tpcc_duckdb_analytic")

function thread_init()

   drv = sysbench.sql.driver()
   con = drv:connect()

   set_isolation_level(drv,con) 

   if drv:name() == "mysql" then 
     -- With DuckDB: autocommit=1 (the transactions have their own BEGIN /
     -- COMMIT; MySQL offloads no query inside a multi-statement one).
     con:query(duckdb_on() and "SET autocommit=1" or "SET autocommit=0")
   end
   if analytic_thread() then
     analytic_init()
   end
   
end

function thread_done()
   if analytic_thread() then
     analytic_done()
   end
   con:disconnect()
end

function event()
  -- Analytic threads run a CH-benCHmark query instead of a transaction.
  if analytic_thread() then
    analytic_event()
    return
  end
  -- print( NURand (1023,1,3000))
  local purge_weight = tonumber(sysbench.opt.purge_weight) or 1
  local max_trx =  sysbench.opt.enable_purge == "yes" and 23 + purge_weight or 23
  local trx_type = sysbench.rand.uniform(1,max_trx)
  if trx_type <= 10 then
    trx="new_order"
  elseif trx_type <= 20 then
    trx="payment"
  elseif trx_type <= 21 then
    trx="orderstatus"
  elseif trx_type <= 22 then
    trx="delivery"
  elseif trx_type <= 23 then
    trx="stocklevel"
  else
    trx="purge"
  end

-- Execute transaction
   _G[trx]()

-- check reconnect
   check_reconnect()
end

function sysbench.hooks.before_restart_event(err)
  con:query("ROLLBACK")
  -- A purge restarted after an error must not leave its tag to the next
  -- transaction of the session.
  if duckdb_on() then
    con:query("SET gtid_next = 'AUTOMATIC'")
  end
end

function sysbench.hooks.report_intermediate(stat)
-- --   print("my stat: ", val)
   if  sysbench.opt.report_csv == "yes" then
   	sysbench.report_csv(stat)
   else
   	sysbench.report_default(stat)
   end
end

function sysbench.hooks.report_cumulative(stat)
   if sysbench.opt.stats_format == "csv" then
         sysbench.report_cumulative_csv(stat)
   end
end
-- vim:ts=4 ss=4 sw=4 expandtab
