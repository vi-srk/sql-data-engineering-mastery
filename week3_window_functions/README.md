# Week 3: SQL Window Functions — Analytics, Framing & Deduplication

## Overview: What We Are Going to Do in This Lab
In this lab, we use DuckDB and SQL window functions (`OVER (...)`) on `customers` and `orders` to compute running totals, period-over-period comparisons, rankings, and latest-state snapshots—without collapsing rows the way `GROUP BY` does.

If you are newer to data engineering, don't skip terms like **CDC** or **partitioning**—we use them throughout this guide and define each one right where it appears:

* **Window function:** A calculation (`SUM()`, `LAG()`, `ROW_NUMBER()`) over a "window" of related rows while keeping every individual row in the result set.
* **Partitioning (`PARTITION BY`):** Splitting rows into independent buckets (for example, one bucket per `customer_id`) so calculations reset inside each bucket.
* **Window frame:** The subset of rows inside a partition that SQL looks at for the current row (such as from the start of the partition up to the current row).
* **CDC (Change Data Capture):** A pipeline pattern that records row-level changes (`INSERT`, `UPDATE`, `DELETE`) from a source database or event stream rather than only full table dumps.
* **Fan-out:** Accidentally multiplying rows when joining or ingesting multi-event history without deduplicating first, which inflates sums and counts.

---

## Deep-Dive Notes
* [Window Frames (`ROWS` vs. `RANGE`), `QUALIFY`, & CDC Deduplication](./window_frames_and_cdc_dedup.md) — Why `ROWS` avoids same-date tie bugs, how `QUALIFY` replaces boilerplate deduplication CTEs in DuckDB, and how to handle CDC delete events safely.

---

## Why Window Functions Matter (and Where They Fit in ETL/ELT)
Standard `GROUP BY` folds multiple rows into one summary row—great for a single KPI card, terrible if you need each order alongside its customer's running spend or previous order amount.

In a layered warehouse (`raw_*` → `stg_*` → `int_*` → `fct_*` → `rpt_*`), window functions live mostly in **Intermediate (`int_*`)** and **Mart / Reporting (`fct_*` / `rpt_*`)** models (and sometimes late **Staging (`stg_*`)** deduplication):

* **Customer & revenue analytics:** Cumulative spend, rolling averages, and order-to-order deltas.
* **Cohort & retention reporting:** Ranking a customer's first, second, and latest orders.
* **CDC & stream landing prep:** Turning append-only change logs into clean, one-row-per-entity snapshots before downstream joins or upserts.

---

## Core Concepts Before the Queries

| Term | Plain-English Meaning | Why It Matters in Pipelines |
| :--- | :--- | :--- |
| `OVER (PARTITION BY ... ORDER BY ...)` | Defines the grouping and sort order for a window calculation | Keeps row-level detail while computing per-customer or per-date metrics |
| Frame (`ROWS` / `RANGE`) | Controls which rows in the partition are included in the calculation | Prevents off-by-one bugs in running totals and moving averages |
| Deterministic tie-breaker | Extra `ORDER BY` columns (like `o.order_id DESC`) when primary keys/dates tie | Guarantees the same winner across retries and warehouse engines |
| CDC (Change Data Capture) | Streams or logs of row mutations (`INSERT` / `UPDATE` / `DELETE`) | Lets incremental pipelines sync changes without scanning entire source tables |
| Snapshot / latest-state table | A table holding one current row per business key | Protects BI dashboards and `ON CONFLICT` upserts from duplicate-key collisions |

---

## Walkthrough of the Week 3 Patterns

### 1. Running Totals & Cumulative Metrics (`SUM() OVER (...)`)
* **Context & Problem:** Finance and growth teams often need both an individual transaction and how that customer's balance has grown over time. Using `GROUP BY customer_id` would erase individual `order_id` rows.
* **How It Works:** `PARTITION BY o.customer_id` resets the cumulative sum for each customer, while `ORDER BY o.order_date, o.order_id` defines chronological progression and breaks same-day ties.
* **Pipeline Stage & Gotcha:** Lives in `int_*` or `fct_*` order-ledger models. Watch `NULL` amounts and default frame behavior when `ORDER BY` is present (in SQL, `ORDER BY` inside `OVER()` defaults to a `RANGE` frame that groups peer rows together unless you specify `ROWS BETWEEN ...`).

### 2. Period-over-Period Comparisons (`LAG()` / `LEAD()`)
* **Context & Problem:** Comparing a customer's current order against their previous order (or checking time between orders) normally requires awkward self-joins.
* **How It Works:** `LAG(o.amount) OVER (PARTITION BY o.customer_id ORDER BY o.order_date, o.order_id)` pulls the prior row's value inside the same customer partition, while `LEAD()` looks ahead to the next row.
* **Pipeline Stage & Gotcha:** Lives in `int_*` enrichment or `rpt_*` retention tables. The first row in every partition returns `NULL` for `LAG()`, so guard subtractions (`amount - prev_amount`) or use `COALESCE()` carefully.

### 3. Ranking Within Groups (`RANK()`, `DENSE_RANK()`, `ROW_NUMBER()`)
* **Context & Problem:** "Top orders per customer" or "latest activity per account" needs relative ordering inside each group.
* **How It Works:**
  * `ROW_NUMBER()` assigns unique sequential integers (`1, 2, 3, ...`)—always breaking ties arbitrarily unless extra `ORDER BY` columns exist.
  * `RANK()` gives ties the same number and skips the next number (`1, 1, 3`).
  * `DENSE_RANK()` gives ties the same number without gaps (`1, 1, 2`).
* **Pipeline Stage & Gotcha:** Pick the function that matches the business rule—use `ROW_NUMBER()` for strict 1-per-key deduplication, not for tie-aware leaderboards.

### 4. Deduplication Pattern (`ROW_NUMBER()` + `WHERE row_num = 1`)

#### What We Are Trying to Accomplish (and Why It Matters)
In real data pipelines, upstream systems rarely deliver a neat "one row per entity" snapshot. If you ingest raw event streams or CDC feeds—logs that emit a new record every time an order is created, updated, or cancelled—the same `order_id` or `customer_id` can appear multiple times.

If a dashboard or customer-profile table queries that raw log directly with a normal `JOIN`, you get **fan-out / duplicate rows**, which inflates counts and confuses downstream consumers. This query turns multi-row history into a **latest-state snapshot**: one row per customer, representing their single most recent order, enriched with `customer_name` from `customers`.

* **Pipeline stage:** Staging-to-Intermediate / Mart models (or `dbt` snapshot/incremental prep) before BI queries or `ON CONFLICT` upserts.
* **Real-world examples:** Showing a support agent Alice's latest order (`103` on `2026-02-10`), or collapsing CDC batches so one key isn't updated twice in the same load.
* **Trade-off to watch:** `ROW_NUMBER()` forces one winner per partition, and the newest order can have `status = 'CANCELLED'`—so filter `status` before ranking if you need the latest completed order.

```sql
WITH ranked_orders AS (
    SELECT
        o.order_id,
        o.customer_id,
        c.customer_name,
        o.order_date,
        o.status,
        o.amount,
        ROW_NUMBER() OVER (
            PARTITION BY o.customer_id
            ORDER BY o.order_date DESC, o.order_id DESC
        ) AS row_num
    FROM orders o
    JOIN customers c
        ON o.customer_id = c.customer_id
)
SELECT
    order_id,
    customer_id,
    customer_name,
    order_date,
    status,
    amount
FROM ranked_orders
WHERE row_num = 1
ORDER BY
    customer_id;
```

#### How It Works (Step by Step)
1. **Join & enrich:** Combines `orders` with `customers` on `customer_id` so the final rows include `customer_name`.
2. **Rank per customer:** `PARTITION BY o.customer_id` restarts `row_num` at `1` for each customer, and `ORDER BY o.order_date DESC, o.order_id DESC` places the newest order first.
3. **Why a CTE is required:** SQL evaluates `WHERE` before window functions, so `WHERE ROW_NUMBER() OVER (...) = 1` is invalid in the same `SELECT`. Wrapping in `ranked_orders` lets the outer query filter `row_num = 1` (or in DuckDB, you can also use `QUALIFY`).

---

## How to Run This Lab in DuckDB (Windows Command Prompt)
1. Open Command Prompt at the repository root:
   ```cmd
   cd C:\Projects\sql-data-engineering-mastery
   ```
2. Start DuckDB with a dedicated Week 3 practice database file:
   ```cmd
   duckdb.exe week3_practice.duckdb
   ```
3. Run your lab script and exit cleanly so the file lock is released:
   ```sql
   .read week3_window_functions/week3_lab.sql
   .exit
   ```




