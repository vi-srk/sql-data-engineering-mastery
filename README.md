# SQL Data Engineering Mastery

Welcome to **SQL Data Engineering Mastery**—a hands-on, 12-week curriculum designed to build production-ready SQL skills for modern data pipelines, analytics engineering, and cloud data warehousing.

Unlike basic SQL tutorials that stop at simple `SELECT` queries, this repository focuses on **how data engineers actually move, validate, transform, and optimize data at scale** using **DuckDB** and standard ANSI SQL.

---

## Who Is This For?
* **Beginners & Analysts** transitioning into Data Engineering who want practical, runnable labs instead of dry theory.
* **Data Engineers** looking for a clean reference guide on idempotent pipelines, window functions, data modeling, and query tuning.

---

## Quick Start: Run Labs Locally

You don't need to install a heavy database server. Every lab runs on **DuckDB**—a fast, single-file analytical database engine.

1. **Clone the repository:**
   ```bash
   git clone https://github.com
   cd sql-data-engineering-mastery
   ```

2. **Download DuckDB CLI:** Grab the `duckdb.exe` (Windows) or `duckdb` (Mac/Linux) binary from [duckdb.org](https://duckdb.org) and place it in the root folder.

3. **Run any weekly lab:**
   ```bash
   cd week1_ddl_constraints
   ..\duckdb.exe week1_practice.duckdb < week1_lab.sql
   ```

---

## 12-Week Curriculum Overview

| Week | Folder | Focus Area | Status |
| :--- | :--- | :--- | :--- |
| **01** | [week1_ddl_constraints](./week1_ddl_constraints) | DDL, Constraints & Bulk Loading | ✅ Done |
| **02** | [week2_transactions_upserts](./week2_transactions_upserts) | ACID Transactions, Upserts & File Locks | ✅ Done |
| **03** | [week3_window_functions](./week3_window_functions) | Window Functions, Deduplication & Sessions | ✅ Done |
| **04** | [week4_recursive_ctes](./week4_recursive_ctes) | Recursive CTEs & Data Lineage | ✅ Done |
| **05** | `week5_json_semi_structured` | JSON Parsing, Unnesting & Pivoting | 🔜 Next |
| **06** | `week6_query_profiling` | Execution Plans & Performance Tuning | ⬜ Planned |
| **07** | `week7_partitioning_clustering` | Partitioning, Clustering & Pruning | ⬜ Planned |
| **08** | `week8_dialect_adaptations` | Snowflake, BigQuery & Databricks Dialects | ⬜ Planned |
| **09** | `week9_dimensional_modeling` | Star/Snowflake Schemas & Grain | ⬜ Planned |
| **10** | `week10_scd_type2` | Slowly Changing Dimensions (SCD Type 2) | ⬜ Planned |
| **11** | `week11_dbt_models` | Modular SQL Transformations with dbt | ⬜ Planned |
| **12** | `week12_testing_ci` | Data Quality Assertions & CI Checks | ⬜ Planned |

---

## Weekly Curriculum Deep Dive

### Phase 1: Data Ingestion, Reliability & Core Transformations

#### Week 1: DDL, Constraints & Bulk Loading (`week1_ddl_constraints`)
* **The Real-World Problem:** Raw CSV files from external vendors often contain missing IDs, negative prices, or duplicate rows that silently corrupt downstream analytics.
* **What You Build:** Schema definitions acting as a "data bouncer" using `PRIMARY KEY`, `NOT NULL`, `UNIQUE`, and `CHECK` constraints alongside fast bulk ingestion (`COPY` / `read_csv`).
* **Key Takeaway:** Catching bad data at the ingestion boundary prevents hours of painful cleanup later in the pipeline.

#### Week 2: ACID Transactions, Upserts & File Locks (`week2_transactions_upserts`)
* **The Real-World Problem:** Pipelines crash mid-run or get re-triggered by orchestrators—causing partial writes or duplicate records if scripts aren't repeatable.
* **What You Build:** Atomic transaction blocks (`BEGIN`, `COMMIT`, `ROLLBACK`), idempotent `MERGE` / `ON CONFLICT` upserts, and concurrency lock tests.
* **Key Takeaway:** Production SQL pipelines must be **idempotent**—running a job 10 times should produce the exact same database state as running it once.

#### Week 3: Window Functions, Deduplication & Sessionization (`week3_window_functions`)
* **The Real-World Problem:** Event streams frequently deliver duplicate webhook payloads, and analysts need running totals or user session timelines without losing row-level detail.
* **What You Build:** Deduplication pipelines using `ROW_NUMBER()`, event-to-event comparisons using `LAG()`/`LEAD()`, and custom sliding window frames (`ROWS BETWEEN`).
* **Key Takeaway:** Window functions let you calculate metrics across related rows without collapsing your dataset like `GROUP BY` does.

#### Week 4: Recursive CTEs & Hierarchical Lineage (`week4_recursive_ctes`)
* **The Real-World Problem:** Real business data—like employee reporting trees, multi-level product categories, and table-to-table data lineage—has unknown nesting depth.
* **What You Build:** Self-referencing queries using `WITH RECURSIVE` (anchor + recursive members) with depth tracking and infinite-loop safeguards.
* **Key Takeaway:** Recursive CTEs allow standard SQL to traverse graphs and parent-child hierarchies cleanly without procedural loops.

---

### Phase 2: Semi-Structured Data, Performance & Cloud Dialects

#### Week 5: JSON Parsing, Unnesting & Pivoting (`week5_json_semi_structured`)
* **The Real-World Problem:** Modern APIs and event logs arrive as deeply nested JSON payloads rather than neat rows and columns.
* **What You Build:** Extraction pipelines that unpack JSON objects, explode nested arrays (`UNNEST`) into relational rows, and reshape metrics with `PIVOT` / `UNPIVOT`.
* **Key Takeaway:** Turning semi-structured payloads into clean tabular models makes raw API data queryable for BI tools.

#### Week 6: Execution Plans & Query Profiling (`week6_query_profiling`)
* **The Real-World Problem:** A query that runs in 1 second on sample data can take 45 minutes and burn cloud credits in production.
* **What You Build:** Query diagnostics using `EXPLAIN ANALYZE` to identify full table scans, expensive hash joins, and memory spills—and refactor them for speed.
* **Key Takeaway:** Learning to read execution plans turns query optimization from guesswork into an engineering discipline.

#### Week 7: Partitioning, Clustering & Storage Pruning (`week7_partitioning_clustering`)
* **The Real-World Problem:** Scanning terabytes of historical Parquet files for a single day's report wastes time and money.
* **What You Build:** Partitioned file layouts and clustered table designs that enable query engines to skip irrelevant data blocks automatically.
* **Key Takeaway:** How you physically organize data on disk matters just as much as how you write your SQL `WHERE` clause.

#### Week 8: Cloud Warehouse Dialect Adaptations (`week8_dialect_adaptations`)
* **The Real-World Problem:** Data engineers routinely switch between Snowflake, BigQuery, Databricks, and DuckDB, each with subtle differences in date math, arrays, and `MERGE` syntax.
* **What You Build:** Side-by-side SQL translations of core pipeline patterns across major cloud data warehouses.
* **Key Takeaway:** Understanding ANSI SQL fundamentals makes adapting to any cloud warehouse dialect effortless.

---

### Phase 3: Data Modeling, History Tracking & Production Engineering

#### Week 9: Dimensional Modeling & Grain (`week9_dimensional_modeling`)
* **The Real-World Problem:** Joining dozens of normalized application tables directly in BI dashboards leads to slow queries and double-counted metrics.
* **What You Build:** Star and Snowflake schemas separating measurable **Fact** tables from descriptive **Dimension** tables with strictly defined grain.
* **Key Takeaway:** Defining the exact grain (what one row represents) is the foundation of trustworthy analytics engineering.

#### Week 10: Slowly Changing Dimensions — SCD Type 2 (`week10_scd_type2`)
* **The Real-World Problem:** When a customer changes their address or subscription tier, overwriting the row erases historical context from past reports.
* **What You Build:** Incremental SCD Type 2 merge pipelines using `valid_from`, `valid_to`, and `is_current` flags to preserve full historical timelines.
* **Key Takeaway:** SCD Type 2 lets analysts ask both *"What is true today?"* and *"What was true when that order happened?"*

#### Week 11: Modular SQL Transformations with dbt (`week11_dbt_models`)
* **The Real-World Problem:** Massive, 1,000-line SQL scripts are impossible to debug, reuse, or test as teams grow.
* **What You Build:** Layered transformation pipelines (`staging` → `intermediate` → `marts`) using modular SQL models, `ref()` dependencies, and Jinja macros.
* **Key Takeaway:** Applying software engineering modularity to SQL keeps complex data warehouses maintainable.

#### Week 12: Data Quality Testing & CI Checks (`week12_testing_ci`)
* **The Real-World Problem:** Silent upstream schema changes or delayed loads can break executive dashboards without throwing a SQL syntax error.
* **What You Build:** Automated data quality assertions (uniqueness, referential integrity, freshness, and volume anomalies) integrated into version-controlled workflows.
* **Key Takeaway:** A data pipeline isn't production-ready until automated tests verify the data it produces.

---

## Repository Structure

```text
sql-data-engineering-mastery/
├── week1_ddl_constraints/         # DDL, constraints & bulk CSV loading
├── week2_transactions_upserts/    # ACID transactions, idempotent upserts & file locks
├── week3_window_functions/        # Custom frames, deduplication & sessionization
├── week4_recursive_ctes/          # Graph traversal & hierarchical lineage
├── week5_json_semi_structured/    # API payload parsing, unnesting & pivoting
├── week6_query_profiling/         # Execution plans, EXPLAIN ANALYZE & bottlenecks
├── week7_partitioning_clustering/ # Physical storage optimization & pruning
├── week8_dialect_adaptations/     # Snowflake, BigQuery & Databricks syntax
├── week9_dimensional_modeling/    # Star/Snowflake schemas & grain definitions
