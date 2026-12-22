# Week 4: Recursive CTEs — Graph Traversal & Hierarchical Lineage

## Overview: What We Are Going to Do in This Lab
In this lab, we build a small `table_lineage` dependency table in DuckDB and use `WITH RECURSIVE` to trace how data flows step by step—from `'ROOT'` source tables (`raw_customers`, `raw_orders`) through staging, intermediate, and fact tables to `rpt_exec_kpis`, recording both `hop_level` and `lineage_path`.

If you are new to data engineering, start with these terms:
* **CTE (Common Table Expression):** A named temporary result set (`WITH ... AS (...)`) that breaks a query into readable stages.
* **Recursive CTE (`WITH RECURSIVE`):** A CTE that references its own prior output to walk connected rows one hop at a time.
* **Graph traversal:** Starting at one or more nodes and following directed edges (`A -> B`) until no new neighbors remain or a guard stops it.
* **Data / hierarchical lineage:** The dependency trail showing where data originates, how it transforms, and which downstream tables or dashboards depend on it.

## Why Standard `JOIN`s Aren't Enough
A fixed chain of `JOIN`s only reaches the number of hops you hardcode. If an org chart gains a 5th reporting level—or a warehouse adds an intermediate transformation—old queries silently miss the deeper nodes until someone rewrites the SQL.

A recursive CTE handles variable depth in one loop:
1. **Anchor member:** Seeds the starting rows (`hop_level = 0`).
2. **Recursive member:** Joins back to the previous pass to advance one hop.
3. **Termination:** Stops when a pass returns 0 rows (or hits a guardrail).

## Pipeline Layers & Real-World Use Cases
`table_lineage` stores **metadata** (edges), not business measures:

| Layer / Prefix | Plain-English Role |
| :--- | :--- |
| `raw_*` (`'ROOT'`) | Untouched source extracts entering the warehouse |
| `stg_*` | Lightly cleaned, typed, and deduplicated staging models |
| `int_*` | Intermediate joins or shaping steps |
| `fct_*` | Core business event/metric tables (can have multiple upstream parents) |
| `rpt_*` | Curated reporting/mart tables for BI and KPIs |

Common engineering uses: incident impact analysis, safe column/table deprecation, PII/compliance tracing, flattening hierarchies, and catching circular dependencies (`A -> B -> A`).

## Walkthrough (`week4_lab.sql`)
1. **Schema & seed:** `PRIMARY KEY (downstream_table, upstream_table)` blocks duplicate edges while allowing multi-parent tables like `fct_customer_revenue`. `'ROOT'` avoids `NULL` inside a primary key, and `INSERT OR IGNORE` keeps re-runs safe.
2. **Anchor (`hop_level = 0`):** Seeds rows where `upstream_table = 'ROOT'`.
3. **Recursive step (`UNION ALL`):** Increments `hop_level` and appends `' -> ' || tl.downstream_table` to `lineage_path`.
4. **Why tables can repeat:** Because `fct_customer_revenue` is fed by both `stg_customers` and `int_order_items`, `UNION ALL` preserves both lineage paths to `rpt_exec_kpis`—useful when checking which upstream failure affects which route.

## Cycle Guardrails (Preventing Infinite Loops)
In production metadata, bad DAG edits can introduce a cycle (`A -> B -> A`). Guard your traversal with both a hop cap and a path check:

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
      AND NOT contains(lt.lineage_path, tl.downstream_table)
)
SELECT *
FROM lineage_tree
ORDER BY hop_level, lineage_path;
```

## How to Run in DuckDB (Windows `cmd.exe`)
```cmd
cd C:\Projects\sql-data-engineering-mastery\week4_recursive_ctes
..\duckdb.exe week4_practice.duckdb
```
Inside DuckDB:
```sql
.read week4_lab.sql
.exit
```