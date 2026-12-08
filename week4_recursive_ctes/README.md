# Week 4: Recursive CTEs — Graph Traversal & Hierarchical Lineage

## Why This Matters in Data Engineering

Real data pipelines are rarely flat tables—they are **directed graphs** (like table-to-table data lineage) or **hierarchies** (like org charts, product categories, or nested bills of materials). A standard `JOIN` only traverses a fixed number of relationships unless you write multiple joins by hand, and you still wouldn't know depth in advance.

A **recursive CTE** (`WITH RECURSIVE`) solves variable-depth traversal in SQL by repeatedly joining a query back to its own previous results until no new rows are produced.

---

## How the Code Works (`week4_lab.sql`)

### 1. Modeling Lineage Edges (`DROP TABLE IF EXISTS`, `CREATE TABLE` & `INSERT OR IGNORE`)

```sql
DROP TABLE IF EXISTS table_lineage;

CREATE TABLE table_lineage (
    downstream_table VARCHAR NOT NULL,
    upstream_table VARCHAR NOT NULL,
    PRIMARY KEY (downstream_table, upstream_table)
);

```

* Each row represents one dependency edge: `upstream_table` feeds `downstream_table`.
* A composite primary key `(downstream_table, upstream_table)` blocks exact duplicate edges while allowing a downstream table (such as `fct_customer_revenue`) to depend on multiple upstream tables.
* Because primary key columns cannot be `NULL`, `'ROOT'` is used to identify top-level source tables (`raw_customers`, `raw_orders`).
* `DROP TABLE IF EXISTS` + `CREATE TABLE` keeps re-runs clean even if the schema changes, and `INSERT OR IGNORE` prevents primary key errors on duplicate seed rows.

### 2. The Anchor Member (Iteration 0)

```sql
SELECT
    downstream_table AS table_name,
    upstream_table,
    0 AS hop_level,
    downstream_table AS lineage_path
FROM table_lineage
WHERE upstream_table = 'ROOT'

```

* Runs first to establish the starting nodes (`hop_level = 0`).
* Sets `lineage_path` to the root table name so subsequent steps can build a readable trail.

### 3. The Recursive Member (`UNION ALL` + Self-Reference)

```sql
UNION ALL

SELECT
    tl.downstream_table AS table_name,
    tl.upstream_table,
    lt.hop_level + 1 AS hop_level,
    lt.lineage_path || ' -> ' || tl.downstream_table AS lineage_path
FROM table_lineage tl
JOIN lineage_tree lt
    ON tl.upstream_table = lt.table_name

```

* `UNION ALL` combines the anchor rows and each newly discovered hop without discarding duplicate paths.
* `JOIN lineage_tree lt ON tl.upstream_table = lt.table_name` matches newly discovered tables in the current step against tables found in the immediately preceding step.
* `lt.hop_level + 1` tracks how many transformations deep each table is from its source.
* `lt.lineage_path || ' -> ' || tl.downstream_table` builds the full path string from source to downstream table using `||` concatenation.

### 4. Reading Multiple Paths (`fct_customer_revenue` & `rpt_exec_kpis`)

* `fct_customer_revenue` receives data from both `stg_customers` (hop 2) and `int_order_items` (hop 3).
* Because `rpt_exec_kpis` depends on `fct_customer_revenue`, it appears along both lineage paths (at hop 3 and hop 4).
* Preserving every path is valuable during incident debugging and impact analysis when you need to trace every route from a source table to a downstream dashboard or report.

---

## How to Run in DuckDB (Windows Command Prompt)

1. Open Command Prompt in `week4_recursive_ctes`:
```cmd
cd C:\Projects\sql-data-engineering-mastery\week4_recursive_ctes

```


2. Start DuckDB with the Week 4 database file:
```cmd
..\duckdb.exe week4_practice.duckdb

```


3. Run the lab script:
```sql
.read week4_lab.sql

```


4. Exit DuckDB when finished so the database file lock is released:
```sql
.exit

```