# Week 4: Recursive CTEs — Graph Traversal & Hierarchical Lineage

## Overview: What We Are Going to Do in This Lab
In this lab, we build a metadata dependency table called `table_lineage` in **DuckDB** and run a **recursive CTE** (`WITH RECURSIVE`) to trace how data flows step by step—from `'ROOT'` source tables (`raw_customers`, `raw_orders`) through staging, intermediate, and fact tables all the way to `rpt_exec_kpis`, recording both `hop_level` and `lineage_path`.

If you are brand new to data engineering, start with these core concepts (we keep the jargon and define it plainly):
* **CTE (Common Table Expression):** A temporary named result set defined with `WITH ... AS (...)` so multi-stage SQL reads in logical steps.
* **Recursive CTE (`WITH RECURSIVE`):** A CTE that references its own prior output to walk connected rows one hop at a time until no new rows match (or a guard stops it).
* **Directed graph:** A network of nodes (tables, employees, categories) connected by one-way edges (`upstream_table -> downstream_table`).
* **Graph traversal:** Walking from starting nodes along connected edges step by step to discover neighbors, then neighbors of neighbors.
* **Hierarchical lineage:** Tracing upstream origins, transformations, and downstream consumers across multiple hops.
* **Metadata vs. data:** `table_lineage` stores **metadata** (which tables feed which tables), not actual customer rows or revenue totals.
* **Fan-in / diamond dependency:** When a downstream table has more than one upstream parent (here, `fct_customer_revenue` reads from both `stg_customers` and `int_order_items`), creating multiple paths to the same final report.

---

## Why Standard `JOIN`s Aren't Enough
A standard self-join only reaches a fixed number of levels you hardcode. If an org chart adds a 5th reporting tier—or a data warehouse inserts a new intermediate model next month—a fixed `JOIN` chain silently misses deeper nodes until someone rewrites the query.

A recursive CTE handles variable depth automatically:
1. **Anchor member:** Seeds the starting rows (`hop_level = 0`).
2. **Recursive member:** Joins back to the rows produced in the previous pass to step one level deeper.
3. **Stop condition:** Terminates when a pass returns 0 new rows (or hits an explicit depth/cycle guard).

---

## Pipeline Layers & Real-World Use Cases

| Layer / Prefix | Plain-English Role |
| :--- | :--- |
| `raw_*` (`'ROOT'`) | Untouched source extracts entering the warehouse with no upstream table in this graph |
| `stg_*` | Lightly cleaned staging models (consistent types, column names, basic deduplication) |
| `int_*` | Intermediate shaping/joining steps before core business tables |
| `fct_*` | Core business event/metric tables (may combine multiple upstream parents) |
| `rpt_*` | Curated reporting or executive KPI tables |

Where engineers use this in real pipelines:
* **Incident root-cause & impact analysis:** Pinpointing every staging, fact, and executive report affected by a broken upstream load.
* **Schema & deprecation safety:** Checking downstream consumers before renaming or dropping a column or table.
* **Compliance & PII auditing:** Tracing where sensitive fields enter and where they are exposed.
* **Hierarchies & rollups:** Flattening org charts, category trees, or multi-level bills of materials.
* **DAG / cycle checks:** Spotting circular references (`A -> B -> A`) before they break schedulers or cause infinite loops.

---

## Complete Script Walkthrough (`week4_lab.sql`)

```sql
-- Week 4: Recursive CTEs (Graph Traversal & Hierarchical Lineage)

DROP TABLE IF EXISTS table_lineage;

CREATE TABLE table_lineage (
    downstream_table VARCHAR NOT NULL,
    upstream_table VARCHAR NOT NULL, -- 'ROOT' means source/root table with no upstream parent
    PRIMARY KEY (downstream_table, upstream_table)
);

-- Idempotent seed data representing a multi-hop data pipeline
INSERT OR IGNORE INTO table_lineage (downstream_table, upstream_table) VALUES
    ('raw_orders', 'ROOT'),
    ('raw_customers', 'ROOT'),
    ('stg_orders', 'raw_orders'),
    ('stg_customers', 'raw_customers'),
    ('int_order_items', 'stg_orders'),
    ('fct_customer_revenue', 'int_order_items'),
    ('fct_customer_revenue', 'stg_customers'),
    ('rpt_exec_kpis', 'fct_customer_revenue');

-- Trace full lineage starting from root tables (where upstream_table = 'ROOT')
WITH RECURSIVE lineage_tree AS (
    -- 1. Anchor member: root/source tables with no upstream parent
    SELECT
        downstream_table AS table_name,
        upstream_table,
        0 AS hop_level,
        downstream_table AS lineage_path
    FROM table_lineage
    WHERE upstream_table = 'ROOT'

    UNION ALL

    -- 2. Recursive member: join back to find tables fed by already-visited tables
    SELECT
        tl.downstream_table AS table_name,
        tl.upstream_table,
        lt.hop_level + 1 AS hop_level,
        lt.lineage_path || ' -> ' || tl.downstream_table AS lineage_path
    FROM table_lineage tl
    JOIN lineage_tree lt
        ON tl.upstream_table = lt.table_name
)
SELECT
    table_name,
    upstream_table,
    hop_level,
    lineage_path
FROM lineage_tree
ORDER BY
    hop_level,
    lineage_path;
```

### 1. Reset & Schema (`DROP TABLE IF EXISTS` + `CREATE TABLE`)
* `DROP TABLE IF EXISTS table_lineage;` removes any prior version so schema edits during lab iteration don't leave stale columns behind.
* `downstream_table VARCHAR NOT NULL` and `upstream_table VARCHAR NOT NULL` store edge endpoints as text.
* `PRIMARY KEY (downstream_table, upstream_table)` is a **composite primary key**: it blocks duplicate identical edges while still letting `fct_customer_revenue` have two separate parents (`int_order_items` and `stg_customers`).
* **Why `'ROOT'` instead of `NULL`?** Columns in a `PRIMARY KEY` cannot be `NULL`, so `'ROOT'` acts as an explicit, readable sentinel for top-level sources.

### 2. Explicit-Column Idempotent Seed (`INSERT OR IGNORE`)
* Listing `(downstream_table, upstream_table)` explicitly protects the insert if columns are reordered later.
* `INSERT OR IGNORE` makes re-running the script safe by skipping already-present composite keys.
* All **8 seeded edges** in the lab:
  * **Hop 0 (roots):** `('raw_orders', 'ROOT')`, `('raw_customers', 'ROOT')`
  * **Hop 1 (staging):** `('stg_orders', 'raw_orders')`, `('stg_customers', 'raw_customers')`
  * **Hop 2 (intermediate):** `('int_order_items', 'stg_orders')`
  * **Fan-in to fact:** `('fct_customer_revenue', 'int_order_items')`, `('fct_customer_revenue', 'stg_customers')`
  * **Reporting:** `('rpt_exec_kpis', 'fct_customer_revenue')`

### 3. Anchor Member (`hop_level = 0`)
* `WITH RECURSIVE lineage_tree AS (...)` declares the recursive CTE.
* Filters `WHERE upstream_table = 'ROOT'` to seed `raw_customers` and `raw_orders` once.
* Aliases `downstream_table AS table_name`, keeps `upstream_table`, sets `0 AS hop_level`, and initializes `lineage_path` to the starting table's name.

### 4. Recursive Member (`UNION ALL` + Self-Reference)
* `UNION ALL` stacks rows from each iteration without discarding distinct paths (preserving both routes through `fct_customer_revenue` to `rpt_exec_kpis`).
* `FROM table_lineage tl JOIN lineage_tree lt ON tl.upstream_table = lt.table_name` matches edges whose parent equals a table reached in the previous iteration.
* `lt.hop_level + 1 AS hop_level` increments depth on every hop.
* `lt.lineage_path || ' -> ' || tl.downstream_table` concatenates the human-readable traversal trail.

### 5. Outer Projection & Ordering
* Explicitly selects `table_name, upstream_table, hop_level, lineage_path` (rather than `SELECT *`) so the output contract is clear.
* Note what `upstream_table` means on each row: it is that **specific edge's** direct parent for that hop, not necessarily the original root.
* `ORDER BY hop_level, lineage_path` sorts results from shallowest to deepest and keeps multi-path branches deterministic.

---

## Tracing the Loop Step by Step
1. **Anchor (`hop_level = 0`):** Finds `raw_customers` and `raw_orders`.
2. **Pass 1 (`hop_level = 1`):** Matches `stg_customers` (from `raw_customers`) and `stg_orders` (from `raw_orders`).
3. **Pass 2 (`hop_level = 2`):** Matches `fct_customer_revenue` (from `stg_customers`) and `int_order_items` (from `stg_orders`).
4. **Pass 3 (`hop_level = 3`):** Matches `rpt_exec_kpis` (via `stg_customers -> fct_customer_revenue`) and `fct_customer_revenue` (via `int_order_items`).
5. **Pass 4 (`hop_level = 4`):** Matches `rpt_exec_kpis` along the second path (`raw_orders -> stg_orders -> int_order_items -> fct_customer_revenue -> rpt_exec_kpis`).
6. **Termination:** Next pass finds 0 new matches, so recursion stops.

---

## Cycle Guardrails (Preventing Infinite Loops)
If a bad metadata edit introduces a cycle (`A -> B -> A`), an unguarded recursive CTE can loop infinitely. Add both a **hop ceiling** and a **token-aware cycle check** (preferring a split list over a raw substring check so names like `orders` don't false-match `raw_orders`):

```sql
WITH RECURSIVE lineage_tree AS (
    SELECT
        downstream_table AS table_name,
        upstream_table,
        0 AS hop_level,
        downstream_table AS lineage_path
    FROM table_lineage
    WHERE upstream_table = 'ROOT'

    UNION ALL

    SELECT
        tl.downstream_table AS table_name,
        tl.upstream_table,
        lt.hop_level + 1 AS hop_level,
        lt.lineage_path || ' -> ' || tl.downstream_table AS lineage_path
    FROM table_lineage tl
    JOIN lineage_tree lt
        ON tl.upstream_table = lt.table_name
    WHERE lt.hop_level < 10
      AND NOT list_contains(string_split(lt.lineage_path, ' -> '), tl.downstream_table)
)
SELECT
    table_name,
    upstream_table,
    hop_level,
    lineage_path
FROM lineage_tree
ORDER BY
    hop_level,
    lineage_path;
```

---

## Common Beginner Gotchas & How to Run (Windows `cmd.exe`)
* **`.read` is a DuckDB dot-command:** Run it *inside* `duckdb.exe` (when the prompt shows `D`), not directly in `cmd.exe`.
* **File locks:** While `duckdb.exe` holds `week4_practice.duckdb` open, other processes cannot write to it; exit cleanly with `.exit`.

```cmd
cd C:\Projects\sql-data-engineering-mastery\week4_recursive_ctes
..\duckdb.exe week4_practice.duckdb
```
```sql
.read week4_lab.sql
.exit
```