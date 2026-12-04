-- Copyright (C) 2006-2017 Vadim Tkachenko, Percona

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

-- -----------------------------------------------------------------------------
-- Check data code for TPCC benchmarks.
-- -----------------------------------------------------------------------------


require("tpcc_duckdb_common")
require("tpcc_duckdb_analytic")


function check_tables(drv, con, warehouse_num)

    straight_join_hint=","
    
    if drv:name() == "mysql" then
      straight_join_hint = "STRAIGHT_JOIN"
    end   


    local pass1 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query("SELECT d_w_id,sum(d_ytd)-max(w_ytd) diff FROM district"..table_num..",warehouse"..table_num.." WHERE d_w_id=w_id AND w_id="..warehouse_num.." group by d_w_id") 
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d_tax = tonumber(row[2])
            if d_tax ~= 0 then
                pass1=0
                print(string.format("Check 1, warehouse: %d, table %d FAILED!!!", warehouse_num, table_num))
            end
        end
    end
    
    if pass1 ~= 1 then
        print(string.format("Check 1, warehouse: %d FAILED!!!", warehouse_num))
    else
        print(string.format("Check 1, warehouse: %d PASSED", warehouse_num))
    end

-- CHECK 2 
-- select dis.d_id, d_next_o_id-1,mo,mno from district1 dis, (select o_d_id,max(o_id) mo from orders1 where o_w_id=1 group by o_d_id) q, (select no_d_id,max(no_o_id) mno from new_orders1 where no_w_id=1 group by no_d_id) no where d_w_id=1 and q.o_d_id=dis.d_id and no.no_d_id=dis.d_id


    local pass2 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format("SELECT dis.d_id, d_next_o_id-1,mo,mno FROM district%d dis, (SELECT o_d_id,max(o_id) mo FROM orders%d WHERE o_w_id=%d GROUP BY o_d_id) q, (select no_d_id,max(no_o_id) mno from new_orders%d where no_w_id=%d group by no_d_id) no where d_w_id=%d and q.o_d_id=dis.d_id and no.no_d_id=dis.d_id", table_num,table_num,warehouse_num, table_num, warehouse_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[2])
            local d2 = tonumber(row[3])
            local d3 = tonumber(row[4])
            if d1 ~= d2 then
                pass2=0
            end
            if d1 ~= d3 then
                pass2=0
            end
        end
    end
    
    if pass2 == 1 then
        print(string.format("Check 2, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 2, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass3 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format("select no_d_id,max(no_o_id)-min(no_o_id)+1,count(*) from new_orders%d where no_w_id=%d group by no_d_id",table_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[2])
            local d2 = tonumber(row[3])
            if d1 ~= d2 then
                pass3=0
            end
        end
    end
    
    if pass3 == 1 then
        print(string.format("Check 3, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 3, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass4 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format([[SELECT count(*) 
                                         FROM (SELECT o_d_id, SUM(o_ol_cnt) sm1, MAX(cn) as cn
                                                 FROM orders%d,(SELECT ol_d_id, COUNT(*) cn 
                                                                  FROM order_line%d 
                                                                 WHERE ol_w_id=%d GROUP BY ol_d_id) ol 
                                                WHERE o_w_id=%d AND ol_d_id=o_d_id GROUP BY o_d_id) t1 
                                         WHERE sm1<>cn]],table_num, table_num, warehouse_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[1])
            if d1 ~= 0 then
                pass4=0
            end
        end
    end
    
    if pass4 == 1 then
        print(string.format("Check 4, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 4, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass5 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format("SELECT count(*) FROM orders%d LEFT JOIN new_orders%d ON (no_w_id=o_w_id AND o_d_id=no_d_id AND o_id=no_o_id) where o_w_id=%d and ((o_carrier_id IS NULL and no_o_id IS  NULL) OR (o_carrier_id IS NOT NULL and no_o_id IS NOT NULL  )) ",table_num, table_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[1])
            if d1 ~= 0 then
                pass5=0
            end
        end
    end
    
    if pass5 == 1 then
        print(string.format("Check 5, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 5, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass7 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format("SELECT count(*) FROM orders%d, order_line%d WHERE o_id=ol_o_id AND o_d_id=ol_d_id AND ol_w_id=o_w_id AND o_w_id=%d AND ((ol_delivery_d IS NULL and o_carrier_id IS NOT NULL) or (o_carrier_id IS NULL and ol_delivery_d IS NOT NULL ))",table_num, table_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[1])
            if d1 ~= 0 then
                pass7=0
            end
        end
    end
    
    if pass7 == 1 then
        print(string.format("Check 7, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 7, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass8 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format("SELECT count(*) cn FROM (SELECT w_id,w_ytd,SUM(h_amount) sm FROM history%d,warehouse%d WHERE h_w_id=w_id and w_id=%d GROUP BY w_id) t1 WHERE w_ytd<>sm",table_num, table_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[1])
            if d1 ~= 0 then
                pass8=0
            end
        end
    end
    
    if pass8 == 1 then
        print(string.format("Check 8, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 8, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass9 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format("SELECT COUNT(*) FROM (select d_id,d_w_id,sum(d_ytd) s1 from district%d group by d_id,d_w_id) d,(select h_d_id,h_w_id,sum(h_amount) s2 from history%d WHERE  h_w_id=%d group by h_d_id, h_w_id) h WHERE h_d_id=d_id AND d_w_id=h_w_id and d_w_id=%d and s1<>s2",table_num, table_num, warehouse_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[1])
            if d1 ~= 0 then
                pass9=0
            end
        end
    end
    
    if pass9 == 1 then
        print(string.format("Check 9, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 9, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass10 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format([[SELECT count(*) 
                                          FROM (  SELECT  c.c_id, c.c_d_id, c.c_w_id, c.c_balance c1, 
                                                         (SELECT sum(ol_amount) FROM orders%d ]] .. straight_join_hint .. [[ order_line%d 
                                                           WHERE OL_W_ID=O_W_ID 
                                                             AND OL_D_ID = O_D_ID 
                                                             AND OL_O_ID = O_ID 
                                                             AND OL_DELIVERY_D IS NOT NULL 
                                                             AND O_W_ID=c.c_w_id 
                                                             AND O_D_ID=c.C_D_ID 
                                                             AND O_C_ID=c.C_ID) sm, (SELECT  sum(h_amount)  from  history%d 
                                                                                      WHERE H_C_W_ID=c.C_W_ID 
                                                                                        AND H_C_D_ID=c.C_D_ID 
                                                                                        AND H_C_ID=c.C_ID) smh 
                                                   FROM customer%d c 
                                                  WHERE  c.c_w_id=%d ) t 
                                         WHERE c1<>sm-smh]],table_num, table_num, table_num, table_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[1])
            if d1 ~= 0 then
                pass10=0
            end
        end
    end
    
    if pass10 == 1 then
        print(string.format("Check 10, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 10, warehouse: %d FAILED!!!", warehouse_num))
    end

    local pass12 = 1
    for table_num = 1, sysbench.opt.tables do 
        -- print(string.format("Checking  tables: %d for warehouse: %d\n", table_num, warehouse_num))
        rs  = con:query(string.format([[SELECT count(*) FROM (SELECT  c.c_id, c.c_d_id, c.c_balance c1, c_ytd_payment, 
                                         (SELECT sum(ol_amount) FROM orders%d ]] .. straight_join_hint .. [[ order_line%d 
                                         WHERE OL_W_ID=O_W_ID AND OL_D_ID = O_D_ID AND OL_O_ID = O_ID AND OL_DELIVERY_D IS NOT NULL AND 
                                         O_W_ID=c.c_w_id AND O_D_ID=c.C_D_ID AND O_C_ID=c.C_ID) sm FROM customer%d c WHERE  c.c_w_id=%d) t1 
                                         WHERE c1+c_ytd_payment <> sm ]] ,table_num, table_num, table_num, warehouse_num))
        
        for i = 1, rs.nrows do
            row = rs:fetch_row()
            local d1 = tonumber(row[1])
            if d1 ~= 0 then
                pass12=0
            end
        end
    end
    
    if pass12 == 1 then
        print(string.format("Check 12, warehouse: %d PASSED", warehouse_num))
    else
        print(string.format("Check 12, warehouse: %d FAILED!!!", warehouse_num))
    end
end


-- -----------------------------------------------------------------------------
-- duckdb_check (DUCKDB_SE, 2026-12-02), Copyright (c) 2026-present, Marco
-- Tusa. Run after the workload, with no other writes: waits until the DuckDB
-- binlog applier has applied everything, then
--   1. runs each query on InnoDB (use_secondary_engine = OFF) and again with
--      ON (offload thresholds 0): when DuckDB ran it the two results must be
--      identical (rows compared as sorted text); when it did not, the query
--      is reported as refused with the plugin's reason (InnoDB answers such
--      queries: never a wrong result);
--   2. for every table, InnoDB's row count against DuckDB's live rows, and,
--      for the tables of --duckdb_history, DuckDB's archived rows (FULL
--      minus LIVE) against the rows the tagged purges deleted
--      (duckdb_purge_log).
-- -----------------------------------------------------------------------------

local function status(con, name)
   local _, value = con:query_row("SHOW GLOBAL STATUS LIKE '" .. name .. "'")
   return value
end

local function error_text(e)
   if type(e) == "table" then
      return tostring(e.sql_errmsg or e.errmsg or e.message or "error")
   end
   return tostring(e)
end

-- The rows of a query as sorted lines of text (NULL as NULL), or nil and the
-- error.
local function rows_of(con, sql)
   local ok, rs = pcall(function() return con:query(sql) end)
   if not ok then
      return nil, error_text(rs)
   end
   local out = {}
   if rs ~= nil and rs.nrows ~= nil then
      for _ = 1, rs.nrows do
         local row = rs:fetch_row()
         local parts = {}
         for j = 1, rs.nfields do
            parts[j] = row[j] == nil and "NULL" or tostring(row[j])
         end
         out[#out + 1] = table.concat(parts, "\t")
      end
   end
   table.sort(out)
   return out
end

local function same(a, b)
   if #a ~= #b then
      return false, string.format("%d rows against %d", #a, #b)
   end
   for i = 1, #a do
      if a[i] ~= b[i] then
         return false, "InnoDB: " .. a[i] .. " | DuckDB: " .. b[i]
      end
   end
   return true
end

-- Waits until the applier has applied the whole binary log (state idle, no
-- lag in bytes).
local function wait_applier(con)
   for _ = 1, 600 do
      if status(con, "duckdb_apply_reader_state") == "idle" and
         tonumber(status(con, "duckdb_apply_lag_bytes")) == 0 then
         return
      end
      ffi.C.usleep(1000000)
   end
   error("duckdb_check: the binlog applier did not catch up within 600 s")
end

local result = {identical = 0, different = 0, refused = 0}

local function compare(con, name, sql)
   con:query("SET SESSION use_secondary_engine = OFF")
   local innodb, err = rows_of(con, sql)
   if innodb == nil then
      print(string.format("ERROR     %s: InnoDB: %s", name, err))
      result.different = result.different + 1
      return
   end
   local before = tonumber(status(con, "duckdb_offload_queries"))
   con:query("SET SESSION use_secondary_engine = ON")
   local duckdb
   duckdb, err = rows_of(con, sql)
   local after = tonumber(status(con, "duckdb_offload_queries"))
   con:query("SET SESSION use_secondary_engine = OFF")
   if duckdb == nil then
      print(string.format("ERROR     %s: %s", name, err))
      result.different = result.different + 1
      return
   end
   if after == before then
      print(string.format("REFUSED   %s: %s", name,
                          status(con, "duckdb_offload_last_refusal")))
      result.refused = result.refused + 1
      return
   end
   local ok, why = same(innodb, duckdb)
   if ok then
      print(string.format("IDENTICAL %s (%d rows)", name, #innodb))
      result.identical = result.identical + 1
   else
      print(string.format("DIFFERENT %s: %s", name, why))
      result.different = result.different + 1
   end
end

-- The TPC-C consistency checks of tpcc_duckdb_check.lua, as queries whose
-- whole result is compared, for one warehouse.
local function tpcc_queries(t, w)
   local sj = "STRAIGHT_JOIN"
   return {
      {"check 1", string.format("SELECT d_w_id,sum(d_ytd)-max(w_ytd) diff FROM district%d,warehouse%d WHERE d_w_id=w_id AND w_id=%d group by d_w_id", t, t, w)},
      {"check 2", string.format("SELECT dis.d_id, d_next_o_id-1,mo,mno FROM district%d dis, (SELECT o_d_id,max(o_id) mo FROM orders%d WHERE o_w_id=%d GROUP BY o_d_id) q, (select no_d_id,max(no_o_id) mno from new_orders%d where no_w_id=%d group by no_d_id) no where d_w_id=%d and q.o_d_id=dis.d_id and no.no_d_id=dis.d_id", t, t, w, t, w, w)},
      {"check 3", string.format("select no_d_id,max(no_o_id)-min(no_o_id)+1,count(*) from new_orders%d where no_w_id=%d group by no_d_id", t, w)},
      {"check 4", string.format("SELECT count(*) FROM (SELECT o_d_id, SUM(o_ol_cnt) sm1, MAX(cn) as cn FROM orders%d,(SELECT ol_d_id, COUNT(*) cn FROM order_line%d WHERE ol_w_id=%d GROUP BY ol_d_id) ol WHERE o_w_id=%d AND ol_d_id=o_d_id GROUP BY o_d_id) t1 WHERE sm1<>cn", t, t, w, w)},
      {"check 5", string.format("SELECT count(*) FROM orders%d LEFT JOIN new_orders%d ON (no_w_id=o_w_id AND o_d_id=no_d_id AND o_id=no_o_id) where o_w_id=%d and ((o_carrier_id IS NULL and no_o_id IS  NULL) OR (o_carrier_id IS NOT NULL and no_o_id IS NOT NULL  ))", t, t, w)},
      {"check 7", string.format("SELECT count(*) FROM orders%d, order_line%d WHERE o_id=ol_o_id AND o_d_id=ol_d_id AND ol_w_id=o_w_id AND o_w_id=%d AND ((ol_delivery_d IS NULL and o_carrier_id IS NOT NULL) or (o_carrier_id IS NULL and ol_delivery_d IS NOT NULL ))", t, t, w)},
      {"check 8", string.format("SELECT count(*) cn FROM (SELECT w_id,w_ytd,SUM(h_amount) sm FROM history%d,warehouse%d WHERE h_w_id=w_id and w_id=%d GROUP BY w_id) t1 WHERE w_ytd<>sm", t, t, w)},
      {"check 9", string.format("SELECT COUNT(*) FROM (select d_id,d_w_id,sum(d_ytd) s1 from district%d group by d_id,d_w_id) d,(select h_d_id,h_w_id,sum(h_amount) s2 from history%d WHERE  h_w_id=%d group by h_d_id, h_w_id) h WHERE h_d_id=d_id AND d_w_id=h_w_id and d_w_id=%d and s1<>s2", t, t, w, w)},
      {"check 10", string.format("SELECT count(*) FROM (SELECT c.c_id, c.c_d_id, c.c_w_id, c.c_balance c1, (SELECT sum(ol_amount) FROM orders%d " .. sj .. " order_line%d WHERE OL_W_ID=O_W_ID AND OL_D_ID = O_D_ID AND OL_O_ID = O_ID AND OL_DELIVERY_D IS NOT NULL AND O_W_ID=c.c_w_id AND O_D_ID=c.C_D_ID AND O_C_ID=c.C_ID) sm, (SELECT sum(h_amount) from history%d WHERE H_C_W_ID=c.C_W_ID AND H_C_D_ID=c.C_D_ID AND H_C_ID=c.C_ID) smh FROM customer%d c WHERE c.c_w_id=%d ) t WHERE c1<>sm-smh", t, t, t, t, w)},
      {"check 12", string.format("SELECT count(*) FROM (SELECT c.c_id, c.c_d_id, c.c_balance c1, c_ytd_payment, (SELECT sum(ol_amount) FROM orders%d " .. sj .. " order_line%d WHERE OL_W_ID=O_W_ID AND OL_D_ID = O_D_ID AND OL_O_ID = O_ID AND OL_DELIVERY_D IS NOT NULL AND O_W_ID=c.c_w_id AND O_D_ID=c.C_D_ID AND O_C_ID=c.C_ID) sm FROM customer%d c WHERE c.c_w_id=%d) t1 WHERE c1+c_ytd_payment <> sm", t, t, t, w)},
   }
end

-- Whole-table aggregates, strings included (collations: c_last, i_name).
local function table_queries(t)
   return {
      {"district", string.format("SELECT d_w_id, SUM(d_ytd), SUM(d_next_o_id), COUNT(*) FROM district%d GROUP BY d_w_id", t)},
      {"customer", string.format("SELECT c_w_id, c_d_id, COUNT(*), SUM(c_balance), SUM(c_ytd_payment), SUM(c_payment_cnt), SUM(c_delivery_cnt) FROM customer%d GROUP BY c_w_id, c_d_id", t)},
      {"customer names", string.format("SELECT c_w_id, MIN(c_last), MAX(c_last), COUNT(DISTINCT c_last) FROM customer%d GROUP BY c_w_id", t)},
      {"customer by c_last", string.format("SELECT c_last, COUNT(*), SUM(c_balance) FROM customer%d GROUP BY c_last", t)},
      {"orders", string.format("SELECT o_w_id, o_d_id, COUNT(*), SUM(o_ol_cnt), MAX(o_id), COUNT(o_carrier_id) FROM orders%d GROUP BY o_w_id, o_d_id", t)},
      {"new_orders", string.format("SELECT no_w_id, no_d_id, COUNT(*), MIN(no_o_id), MAX(no_o_id) FROM new_orders%d GROUP BY no_w_id, no_d_id", t)},
      {"order_line", string.format("SELECT ol_w_id, COUNT(*), SUM(ol_amount), SUM(ol_quantity), COUNT(ol_delivery_d) FROM order_line%d GROUP BY ol_w_id", t)},
      {"order_line top items", string.format("SELECT ol_i_id, SUM(ol_quantity) q FROM order_line%d GROUP BY ol_i_id ORDER BY q DESC, ol_i_id LIMIT 20", t)},
      {"history", string.format("SELECT h_w_id, h_d_id, COUNT(*), SUM(h_amount) FROM history%d GROUP BY h_w_id, h_d_id", t)},
      {"stock", string.format("SELECT s_w_id, COUNT(*), SUM(s_quantity), SUM(s_ytd), SUM(s_order_cnt), SUM(s_remote_cnt) FROM stock%d GROUP BY s_w_id", t)},
      {"item", string.format("SELECT COUNT(*), SUM(i_price), MIN(i_name), MAX(i_name) FROM item%d", t)},
   }
end

-- Live and archived rows of each table.
local function check_history(con, t)
   local history = duckdb_history_set()
   for _, base in ipairs(DUCKDB_TABLES) do
      local name = base .. t
      con:query("SET SESSION use_secondary_engine = OFF")
      local innodb = tonumber(con:query_row("SELECT COUNT(*) FROM " .. name))
      con:query("SET SESSION use_secondary_engine = FORCED, duckdb_history_scope = LIVE")
      local ok, live = pcall(function() return tonumber(con:query_row("SELECT COUNT(*) FROM " .. name)) end)
      if not ok then
         print(string.format("ERROR     rows of %s: DuckDB LIVE: %s", name, error_text(live)))
         result.different = result.different + 1
      else
         local line = string.format("%s: InnoDB %d, DuckDB live %d", name, innodb, live)
         local good = innodb == live
         if history[base] then
            con:query("SET SESSION duckdb_history_scope = FULL")
            local okf, full = pcall(function() return tonumber(con:query_row("SELECT COUNT(*) FROM " .. name)) end)
            if not okf then
               line = line .. ", FULL refused: " .. error_text(full) ..
                      " (grant DUCKDB_HISTORY_READER)"
               good = false
            else
               con:query("SET SESSION use_secondary_engine = OFF")
               local purged = tonumber(con:query_row(
                  "SELECT COALESCE(SUM(rows_deleted), 0) FROM duckdb_purge_log WHERE tagged = 1 AND tbl = '" .. name .. "'"))
               line = line .. string.format(", archived %d, purged with the tag %d", full - live, purged)
               good = good and (full - live == purged)
            end
         end
         print(string.format("%s rows of %s", good and "IDENTICAL" or "DIFFERENT", line))
         if good then
            result.identical = result.identical + 1
         else
            result.different = result.different + 1
         end
      end
      con:query("SET SESSION use_secondary_engine = OFF, duckdb_history_scope = LIVE")
   end
end

function cmd_duckdb_check()
   local drv = sysbench.sql.driver()
   local con = drv:connect()
   con:query("SET SESSION autocommit = 1")
   -- Every query that can run in DuckDB does, whatever its cost.
   con:query("SET SESSION secondary_engine_cost_threshold = 0, duckdb_offload_min_rows = 0")
   -- Byte-for-byte comparison: a grouped string must show InnoDB's spelling
   -- or run on InnoDB (duckdb_grouped_spelling = STRICT; the default ANY may
   -- show 'paris' where InnoDB shows 'Paris'). Plugins before the variable
   -- (2026-12-02) behave as STRICT.
   pcall(function() con:query("SET SESSION duckdb_grouped_spelling = STRICT") end)
   print("duckdb_check: waiting for the binlog applier ...")
   wait_applier(con)
   local warehouses = math.min(sysbench.opt.scale, tonumber(sysbench.opt.duckdb_check_warehouses))
   for t = 1, sysbench.opt.tables do
      print(string.format("-- tables of set %d", t))
      check_history(con, t)
      for _, q in ipairs(table_queries(t)) do
         compare(con, q[1] .. " " .. t, q[2])
      end
      -- The analytic queries of --analytic_threads (tpcc_duckdb_analytic.lua).
      for _, q in ipairs(analytic_queries(t)) do
         compare(con, q[1] .. " " .. t, q[2])
      end
      for w = 1, warehouses do
         for _, q in ipairs(tpcc_queries(t, w)) do
            compare(con, string.format("%s, set %d, warehouse %d", q[1], t, w), q[2])
         end
      end
   end
   print(string.format("duckdb_check: %d identical, %d different, %d refused (InnoDB answers them)",
                       result.identical, result.different, result.refused))
   if result.different > 0 then
      print("duckdb_check FAILED")
   else
      print("duckdb_check PASSED")
   end
   con:disconnect()
end

-- vim:ts=4 ss=4 sw=4 expandtab
