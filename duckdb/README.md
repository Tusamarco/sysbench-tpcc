# sysbench-tpcc for the DuckDB secondary engine (DUCKDB_SE)

The TPC-C workload of this repository, extended to test the DuckDB
secondary engine for Percona Server 9.7
([percona-server-duckdb-se](https://github.com/Tusamarco/percona-server-duckdb-se)):
tables with a DuckDB copy, history (`retain_history`), purges archived in
DuckDB, and a check that InnoDB and DuckDB give the same answers.

The scripts in this directory are copies of the ones above (`tpcc*.lua`,
Vadim Tkachenko / Percona, GPL v2), renamed `tpcc_duckdb*.lua` so they never
load the originals by mistake. With `--duckdb=off` (the default) they behave
as the originals.

## Requirements

- **sysbench built from [Tusamarco/sysbench](https://github.com/Tusamarco/sysbench)**,
  not the packaged one: the scripts use its additions (CSV statistics, the
  bulk load patch). Check: `strings $(which sysbench) | grep report_cumulative_csv`
  must print a line.
- Percona Server 9.7 with the DuckDB plugin, configured as SECONDARY_LOAD
  requires: `log_bin`, `binlog_format = ROW`, `binlog_row_image = FULL`,
  `binlog_row_metadata = FULL`, `sync_binlog = 1`; and for tagged purges
  `gtid_mode = ON` (HOWTO.md of the plugin, section 2).
- The sysbench user needs, besides the usual privileges on the database:
  - `DUCKDB_HISTORY_READER` (duckdb_check reads the full history),
  - `TRANSACTION_GTID_TAG` and the right to set `gtid_next`
    (`SYSTEM_VARIABLES_ADMIN` or `SESSION_VARIABLES_ADMIN`), for
    `--purge_tag=on`.
- Run the scripts **from this directory** (`cd duckdb`).

## Step by step

The examples use a socket and the database `sbt`; `$O` holds the options
shared by every step (they must be the same in each one):

```bash
cd sysbench-tpcc/duckdb
mysql -e "CREATE DATABASE sbt"
mysql -e "GRANT DUCKDB_HISTORY_READER, TRANSACTION_GTID_TAG ON *.* TO root@localhost"

O="--db-driver=mysql --mysql-socket=/tmp/mysql.sock --mysql-user=root --mysql-db=sbt \
   --tables=1 --scale=10 --duckdb=on --duckdb_history=orders,order_line,history"
```

1. **Create and fill the tables** (InnoDB, declared `SECONDARY_ENGINE =
   duckdb`; `orders`, `order_line`, `history` with `retain_history`):

   ```bash
   sysbench ./tpcc_duckdb.lua $O --threads=8 prepare
   ```

2. **Load the DuckDB copies** (`ALTER TABLE ... SECONDARY_LOAD`, one set
   of tables per thread). Do it before `run`: a purge made before the load
   is not archived.

   ```bash
   sysbench ./tpcc_duckdb.lua $O --threads=1 duckdb_load
   ```

   Check: `SELECT TABLE_NAME, STATE, RETAIN_HISTORY FROM information_schema.DUCKDB_TABLES;`

3. **Run the workload**, with purges archived in DuckDB:

   ```bash
   sysbench ./tpcc_duckdb.lua $O --threads=8 --time=600 --report-interval=10 \
            --enable_purge=yes --purge_tag=on --purge_weight=2 run
   ```

   The sessions run with `autocommit = 1`: the TPC-C transactions keep
   their own BEGIN / COMMIT, everything else is a statement of its own
   (MySQL never offloads a query inside a multi-statement transaction).

   **With analytic queries in DuckDB while TPC-C runs** (the HTAP case):
   the last `--analytic_threads` threads run analytic queries instead of
   TPC-C transactions (section "Analytic threads" below):

   ```bash
   sysbench ./tpcc_duckdb.lua $O --threads=10 --analytic_threads=2 --analytic_mode=ON \
            --time=600 --report-interval=10 --enable_purge=yes --purge_tag=on run
   ```

4. **Check InnoDB against DuckDB**, with no other writes running:

   ```bash
   sysbench ./tpcc_duckdb.lua $O --threads=1 duckdb_check
   ```

5. The original consistency checks still work: `sysbench ./tpcc_duckdb.lua $O check`.
   After a run with `--enable_purge=yes` the checks that sum history and
   order rows (8, 9, 10, 12) fail by construction, with or without DuckDB:
   the purge deletes those rows from InnoDB. duckdb_check compares InnoDB
   with DuckDB instead, which purges do not affect.

6. **Unload the DuckDB copies, keep the InnoDB tables** (to load them
   again later, or to compare with no copy at all):

   ```bash
   sysbench ./tpcc_duckdb.lua $O --threads=1 duckdb_unload
   ```

   Every copy is unloaded (`ALTER TABLE ... SECONDARY_UNLOAD`, one set of
   tables per thread) **except the history copies** (`retain_history`):
   they hold the archived rows, which exist only in DuckDB, so they are
   skipped with a note. To unload them too, deleting their archived rows:

   ```bash
   sysbench ./tpcc_duckdb.lua $O --threads=1 --duckdb_unload_history=on duckdb_unload
   ```

   This also empties `duckdb_purge_log` (its rows count archived rows
   that are gone), so a later `duckdb_load` and `duckdb_check` start
   clean. Whether a copy has history is read from the server
   (`information_schema.DUCKDB_TABLES`), not from `--duckdb_history`.
   Check: `SELECT TABLE_NAME, STATE, RETAIN_HISTORY FROM
   information_schema.DUCKDB_TABLES;` (no row: no copy left).

7. **Clean up**: unloads the copies (confirming that the archived rows go),
   then drops the tables and the purge log.

   ```bash
   sysbench ./tpcc_duckdb.lua $O cleanup
   ```

## Variant: without purges

To test the copies and the analytic queries without history, leave the
purge out: `--enable_purge` is `no` by default, and `--duckdb_history` can
stay empty (every table is then a plain copy, the same rows as InnoDB).

```bash
O="--db-driver=mysql --mysql-socket=/tmp/mysql.sock --mysql-user=root --mysql-db=sbt \
   --tables=1 --scale=10 --duckdb=on"

sysbench ./tpcc_duckdb.lua $O --threads=8 prepare
sysbench ./tpcc_duckdb.lua $O --threads=1 duckdb_load
sysbench ./tpcc_duckdb.lua $O --threads=10 --analytic_threads=2 --analytic_mode=ON \
         --time=600 --report-interval=10 run
sysbench ./tpcc_duckdb.lua $O --threads=1 duckdb_check
sysbench ./tpcc_duckdb.lua $O check
sysbench ./tpcc_duckdb.lua $O cleanup
```

What changes without purges:

- `duckdb_check` reports no archived rows, and every row count is the
  plain comparison of InnoDB with DuckDB;
- the original consistency checks (`check`) all pass, 8, 9, 10 and 12
  included: no order or history row is deleted;
- no `TRANSACTION_GTID_TAG` privilege is needed (`DUCKDB_HISTORY_READER`
  still is, for duckdb_check);
- you may keep `--duckdb_history=orders,order_line,history`: the tables
  then have history copies that simply never receive an archived row,
  which measures the cost of the history copies without purges.

## Comparing DuckDB with InnoDB on the same load

The same analytic queries, once answered by DuckDB and once by InnoDB, on
the same tables. Only `--analytic_mode` changes between the two runs:

| Run | `--analytic_mode` | Who answers the analytic queries |
|---|---|---|
| DuckDB | `FORCED` | DuckDB, always (an error instead if it cannot; duckdb_check shows none for these queries) |
| InnoDB | `OFF` | InnoDB |

Keep `--duckdb=on` in both runs: the tables, sessions and copies stay the
same, and only the engine that answers changes. (`ON` lets MySQL choose
per query by cost: at a small scale it leaves some queries on InnoDB, see
"Analytic threads" below; use `FORCED` to put the whole analytic load on
DuckDB.)

### 1. TPC-C with analytic queries (HTAP): the main comparison

This is the TPC-C test: TPC-C threads write (new orders, payments,
deliveries, and purges if enabled) while the analytic threads read. The
data changes during a run, so start both runs from the same data: drop
and re-create before each one.

```bash
O="--db-driver=mysql --mysql-socket=/tmp/mysql.sock --mysql-user=root --mysql-db=sbt \
   --tables=1 --scale=10 --duckdb=on"
H="--threads=10 --analytic_threads=2 --time=600 --report-interval=10"
for MODE in FORCED OFF; do
  sysbench ./tpcc_duckdb.lua $O cleanup
  sysbench ./tpcc_duckdb.lua $O --threads=8 prepare
  sysbench ./tpcc_duckdb.lua $O --threads=1 duckdb_load
  sysbench ./tpcc_duckdb.lua $O $H --analytic_mode=$MODE run | tee htap_$MODE.out
done
```

Here the comparison has two sides: how fast the analytic queries are,
and how much they slow TPC-C down. A third run with `--analytic_threads=0`
(`--threads=8`) gives TPC-C alone, the reference for that.

### 2. Read-only baseline: NOT a TPC-C run

> **This is not TPC-C.** With `--analytic_threads` equal to `--threads`
> every thread is an analytic thread: no thread runs a TPC-C
> transaction, **nothing is written** (no new order, payment, delivery or
> purge), and the binlog applier has nothing to apply. It is a read-only
> analytic benchmark that uses the TPC-C tables, nothing more.

What it is good for: the plainest engine-against-engine comparison, the
same analytic queries on exactly the same data in both runs (nothing
changes between them, so no reload is needed), with no write load and no
applier in the way. Use it as a baseline next to the HTAP runs above,
never instead of them, and label its results "read-only baseline, no
writes".

```bash
sysbench ./tpcc_duckdb.lua $O --threads=8 prepare
sysbench ./tpcc_duckdb.lua $O --threads=1 duckdb_load

# --analytic_threads equal to --threads: all threads analytic, no writes
A="--threads=8 --analytic_threads=8 --time=300 --report-interval=10"

# Warm both engines' caches with a short run each (results not kept)
sysbench ./tpcc_duckdb.lua $O $A --time=60 --analytic_mode=OFF run > /dev/null
sysbench ./tpcc_duckdb.lua $O $A --time=60 --analytic_mode=FORCED run > /dev/null

sysbench ./tpcc_duckdb.lua $O $A --analytic_mode=FORCED run | tee baseline_duckdb.out
sysbench ./tpcc_duckdb.lua $O $A --analytic_mode=OFF    run | tee baseline_innodb.out
```

### Reading the results

- **Per query**: at the end each analytic thread prints one line per
  query (runs, how many ran in DuckDB, errors, average time). Averages
  over all threads, per query, side by side:

  ```bash
  for f in htap_FORCED.out htap_OFF.out; do   # or baseline_duckdb.out baseline_innodb.out
    echo "== $f"
    awk '/ runs .* in DuckDB .* avg / {
           i = index($0, " runs "); q = substr($0, 1, i); gsub(/^ +| +$/, "", q)
           split(substr($0, i + 1), f, / +/)   # runs N in DuckDB D errors E avg T s
           n[q] += f[2]; d[q] += f[5]; t[q] += f[2] * f[9]}
         END {for (q in n) printf "  %-28s runs %5d  in DuckDB %5d  avg %.3f s\n", q, n[q], d[q], t[q] / n[q]}' \
         "$f" | sort
  done
  ```

  In the DuckDB run, "in DuckDB" must equal "runs" (with `FORCED` a
  query DuckDB cannot run counts as an error instead).
- **Throughput**: the intermediate reports (`--report-interval`) give
  tps and latency; one analytic query is one event. In the HTAP runs tps
  mixes TPC-C transactions and analytic queries, so compare the TPC-C side
  with the run without analytic threads; in the read-only baseline tps is
  the number of analytic queries per second.
- **Correctness** is not part of a timing run: run `duckdb_check` after
  the DuckDB run (it compares every analytic query's result on both
  engines).

### Make the comparison fair

- **The same server and the same data** for both runs (same `$O`, same
  scale): re-created before each HTAP run, as above; the read-only
  baseline writes nothing, so its runs share the data.
- **Memory**: InnoDB answers from its buffer pool and DuckDB from its own
  cache (`duckdb_memory_limit`). Give both room for the data, or say in
  the results which one had less; a cold InnoDB reads from disk and looks
  slower than it is: hence the warm-up runs.
- **Threads**: DuckDB runs each query on `duckdb_threads` threads, InnoDB
  on one per query; with 8 analytic threads and `duckdb_threads = 8` the
  two engines use the machine differently. Note both settings with the
  results.
- **Scale**: at scale 1 or 2 everything fits in memory and queries take
  milliseconds, where fixed costs (parsing, planning, sending the query
  to DuckDB) weigh most. Compare at the scale you care about (10 and
  above).

## Options added

| Option | Default | Meaning |
|---|---|---|
| `--duckdb` | `off` | `on`: tables created with `SECONDARY_ENGINE = duckdb`, sessions with `autocommit = 1`, the purge log, the commands `duckdb_load` and `duckdb_check`. Requires `--force_pk=1` (the default): a copy needs a primary key. |
| `--duckdb_history` | empty | Tables (without number) created with `"retain_history": true`, e.g. `orders,order_line,history`. |
| `--history_undo_days` | `0` | Adds `"history_undo_days": N` to those tables (at most the server's `duckdb_history_undo_max_retention_days`). |
| `--purge_tag` | `off` | `on`: the purge transaction runs under `gtid_next = 'AUTOMATIC:duckdb_avoid_purge'`, so the tables with `retain_history` keep the purged rows in DuckDB as archived rows. Needs `--enable_purge=yes`. |
| `--purge_weight` | `1` | How often the purge runs among the 23 TPC-C transactions (with `--enable_purge=yes`): 1 is about 4% of the transactions, 2 about 8%. |
| `--duckdb_check_warehouses` | `2` | duckdb_check: the warehouses the TPC-C checks compare (1..N). |
| `--analytic_threads` | `0` | The last N of `--threads` run analytic queries instead of TPC-C transactions. **Equal to `--threads`: no thread runs TPC-C, nothing is written** (the read-only baseline, not a TPC-C run). |
| `--analytic_mode` | `ON` | `use_secondary_engine` of the analytic threads: `ON` (production: DuckDB when the query is worth it), `FORCED` (always DuckDB, or an error), `OFF` (an InnoDB baseline for the same load). |
| `--analytic_wait_applied` | `off` | `on`: the analytic queries wait for the binlog applier (`duckdb_offload_wait_applied`). |
| `--duckdb_unload_history` | `off` | `duckdb_unload`: `on` also unloads the copies with `retain_history`, deleting their archived rows (they exist only in DuckDB), and empties `duckdb_purge_log`. |

New commands: `duckdb_load`, `duckdb_unload`, `duckdb_check`.

## Analytic threads

In production an analytic query reads a large data set and does not need
the last commit of a second ago: the newest changes may still be queued
in the plugin's binlog applier. The analytic threads work that way:

- they are the **last** `--analytic_threads` of `--threads`; the others
  run TPC-C. With `--analytic_threads` equal to `--threads` there is no
  TPC-C thread left: **no writes at all** (see "Read-only baseline");
- `autocommit = 1`, `use_secondary_engine = --analytic_mode`, and no
  wait for the applier (`duckdb_offload_wait_applied = OFF`);
- each event is one query, chosen at random among the CH-benCHmark
  queries that use only the TPC-C tables (Q1, Q3, Q4, Q6, Q12, Q13, Q14,
  Q17, Q18, Q19, Q22; Cole et al., DBTest 2011) and a stock level over all
  warehouses (`tpcc_duckdb_analytic.lua`). Q3 (`c_state LIKE 'A%'`) and Q22
  (`GROUP BY SUBSTRING(c_state, 1, 1)`) exercise strings under
  `utf8mb4_0900_ai_ci`;
- before each query the thread reads the applier lag
  (`duckdb_apply_lag_seconds`): how old the data the query sees can be.

At the end each analytic thread prints, per query: the runs, how many ran
in DuckDB (MySQL's session counter `Secondary_engine_execution_count`,
exact per thread), errors, the average time, and for the queries that ran
on InnoDB the reason (the error with FORCED, the plugin's last refusal
with ON). Example (scale 2, 4 TPC-C threads with tagged purges, 2026-12-02):

```
analytic thread 4 (use_secondary_engine = ON): applier lag met by its queries: average 1.0 s, max 6 s
  CH-Q1                        runs   32  in DuckDB   32  errors   0  avg 0.048 s
  CH-Q13                       runs   22  in DuckDB    0  errors   0  avg 0.656 s
  ...
```

Reading it:

- **ON leaves small queries on InnoDB.** With `ON` MySQL sends a query
  to DuckDB when its estimated cost is above
  `secondary_engine_cost_threshold` or it scans a table of at least
  `duckdb_offload_min_rows` rows (1,000,000 by default). At a small scale
  (`order_line` has about 300,000 rows per warehouse) several CH queries
  stay below both and run on InnoDB, although DuckDB would be faster
  (scale 2: Q13 0.66 s on InnoDB, 0.023 s with FORCED). For a small test,
  lower them on the server (`SET GLOBAL duckdb_offload_min_rows =
  100000`) or use `--analytic_mode=FORCED`; at a realistic size the
  defaults apply.
- **FORCED shows what DuckDB cannot run**: an error per query, with the
  reason.
- **The analytic events count in sysbench's tps and latency**: one
  query is one event. Compare runs with the same `--analytic_threads`, or
  read the TPC-C throughput from a run without them.
- **InnoDB baseline**: for an apples-to-apples comparison keep
  `--duckdb=on` and set `--analytic_mode=OFF`: the same tables, the same
  sessions and purges, only the analytic queries answered by InnoDB. With
  `--duckdb=off` the scripts behave as the originals (`autocommit = 0`, no
  purge tag); the analytic threads then touch no DuckDB setting, so they
  also run against a server without the plugin.
- **Correctness**: duckdb_check runs the same analytic queries on InnoDB
  and in DuckDB after the run and compares the results (the comparison
  cannot be made during the run: the two engines would answer at
  different moments).

## What duckdb_check does

It first waits until the binlog applier has applied everything
(`duckdb_apply_reader_state = idle`, `duckdb_apply_lag_bytes = 0`), then,
for each set of tables:

- **Rows of each table**: InnoDB's count must equal DuckDB's live rows;
  for the `retain_history` tables, DuckDB's archived rows (full history
  minus live rows) must equal the rows the tagged purges deleted, which the
  purge writes in `duckdb_purge_log` in the same transaction.
- **Queries**: aggregates over every table (strings included: `c_last`,
  `i_name` under `utf8mb4_0900_ai_ci`), the analytic queries of the
  analytic threads, and the TPC-C consistency checks of
  `--duckdb_check_warehouses` warehouses, each run on InnoDB
  (`use_secondary_engine = OFF`) and again with `ON` and the offload
  thresholds at 0. When DuckDB ran it, the two results must be identical
  (rows compared as sorted text). It sets `duckdb_grouped_spelling =
  STRICT` for that: under the default `ANY`, a grouped `_ci` string may
  show another spelling of the same value than InnoDB (`paris` for
  `Paris`), which a byte-for-byte comparison would report as different.

Each line says `IDENTICAL`, `DIFFERENT` (a bug: please report it with the
line) or `REFUSED` (DuckDB did not run the query and InnoDB answered, with
the plugin's reason: never a wrong result, a gap in what is offloaded). The
last lines sum them up and say `duckdb_check PASSED` or `FAILED`.

Example (scale 1, tagged purges and 2 analytic threads, 2026-12-02):

```
IDENTICAL rows of history1: InnoDB 31133, DuckDB live 31133, archived 10290, purged with the tag 10290
IDENTICAL rows of order_line1: InnoDB 404196, DuckDB live 404196, archived 9845, purged with the tag 9845
IDENTICAL check 8, set 1, warehouse 1 (1 rows)
IDENTICAL check 9, set 1, warehouse 1 (1 rows)
duckdb_check: 42 identical, 0 different, 0 refused (InnoDB answers them)
duckdb_check PASSED
```

TPC-C checks 8 and 9 (a column dependent on GROUP BY, shown without an
aggregate) ran on InnoDB before the plugin of 2026-12-02 (`REFUSED ...
Binder Error: column "w_ytd" must appear in the GROUP BY clause`); this
check found that gap (DWL-09 item 13).

## Good to know

- **Purges start late.** The purge deletes an order of a customer who has
  more than one order, older than every undelivered order. The initial
  data gives each customer one order, so nothing is purged until the
  deliveries have passed the 900 initial undelivered orders of each
  district: about 1.5 minutes at scale 1 with 4 threads, longer at a
  larger scale. Watch `SELECT tbl, SUM(rows_deleted) FROM
  duckdb_purge_log GROUP BY tbl` or the status
  `duckdb_apply_purge_transactions`.
- **No final summary in the default format.** The scripts (like the
  originals) replace sysbench's final report hook and print it only with
  `--stats_format=csv`; the intermediate reports (`--report-interval`)
  show the throughput.
- **TPC-C deadlocks** (`err/s` in the reports) are normal: sysbench rolls
  the transaction back and runs it again. A purge rolled back this way
  resets `gtid_next`, so its tag never reaches another transaction.
- **duckdb_check needs a quiet server**: with writes running, InnoDB and
  DuckDB would answer at different moments and differ for no fault.
