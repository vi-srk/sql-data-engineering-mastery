# Week 4: Recursive CTEs — Graph Traversal & Hierarchical Lineage

## What We Are Going to Do in This Lab

In this lab, we build a small data lineage table in DuckDB and use a **recursive CTE** (`WITH RECURSIVE`) to trace how data flows from raw source tables all the way to a final executive report.

### Why Standard `JOIN`s Aren't Enough (With a Simple Example)

Imagine an **org chart** where each person lists who they report to:

* **Alice** (CEO — no manager)
* **Bob** reports to **Alice**
* **Carla** reports to **Bob**
* **David** reports to **Carla**

If you use a normal `JOIN`, you have to decide how many levels deep to look ahead of time:

* One `JOIN` only shows **1 step** (`Alice -> Bob`).
* Two `JOIN`s only show **2 steps** (`Alice -> Bob -> Carla`).
* If a new hire joins 5 levels deep tomorrow, a fixed `JOIN` query misses them unless you rewrite the SQL.

Data pipelines work the same way: a dataset might take **2 hops** or **6 hops** from raw ingestion to a dashboard. A **recursive CTE** walks step by step automatically—starting at the beginning, moving one hop at a time, and stopping once there are no more connected rows to find.

---

## What Each Table and Pipeline Layer Means

### 1. The Lineage Mapping Table (`table_lineage`)

Instead of storing actual customer or order rows, `table_lineage` is a **map of table dependencies** (often called a **directed graph** because data flows in one direction: `upstream_table` feeds `downstream_table`):

* `upstream_table`: The source or parent table that supplies data.
* `downstream_table`: The target or child table built from that upstream data.

### 2. What the Pipeline Table Names Mean in Data Engineering

In modern data engineering (like layered warehouse and `dbt`-style architectures), table prefixes tell you what stage the data is in:

* **`raw_customers` & `raw_orders` (Raw / Landing layer):** Untouched source data ingested from external systems (such as an app database, CRM, or payment provider). In our lab, these are the starting points (`'ROOT'`).
* **`stg_customers` & `stg_orders` (Staging layer):** Lightly cleaned and standardized versions of the raw tables (for example, renaming columns consistently, casting timestamps/types, or removing exact duplicates) without heavy business logic yet.
* **`int_order_items` (Intermediate layer):** A stepping-stone transformation that reshapes or enriches staging data (for example, calculating line-item totals or joining order details) before building final business tables.
* **`fct_customer_revenue` (Fact layer):** A business-level table recording measurable events or metrics—here, customer revenue—by combining data from multiple upstream sources (`int_order_items` and `stg_customers`).
* **`rpt_exec_kpis` (Reporting / Mart layer):** A high-level summary table tailored for dashboards or leadership KPIs.

---

## How the Code Works (`week4_lab.sql`)

### Step 1: Create a Clean Lineage Table & Load Sample Relationships

```sql
DROP TABLE IF EXISTS table_lineage;

CREATE TABLE table_lineage (
    downstream_table VARCHAR NOT NULL,
    upstream_table VARCHAR NOT NULL,
    PRIMARY KEY (downstream_table, upstream_table)
);

```

* **`DROP TABLE IF EXISTS` + `CREATE TABLE`:** Starts fresh every time you run the script so old columns or leftover rows don't cause surprises.
* **`PRIMARY KEY (downstream_table, upstream_table)`:** Prevents recording the exact same `downstream_table` + `upstream_table` pair twice, while still letting a table like `fct_customer_revenue` have **multiple** upstream parents (`int_order_items` and `stg_customers`).
* **Why `'ROOT'` instead of `NULL`?** Because both columns are part of the `PRIMARY KEY`, SQL requires them to be `NOT NULL`. We use `'ROOT'` as a clear label for top-level source tables (`raw_customers` and `raw_orders`) that have no upstream parent in the table.
* **`INSERT OR IGNORE INTO`:** Inserts our sample pipeline links safely without throwing an error if the statement is ever re-run.

### Step 2: Anchor Member — Find Where Traversal Starts (`hop_level = 0`)

```sql
SELECT
    downstream_table AS table_name,
    upstream_table,
    0 AS hop_level,
    downstream_table AS lineage_path
FROM table_lineage
WHERE upstream_table = 'ROOT'

```

* This is the **starting point** of the recursive CTE. It runs **once** at the beginning.
* It filters for `upstream_table = 'ROOT'` to grab `raw_customers` and `raw_orders`.
* It sets `hop_level = 0` (zero transformation hops so far) and starts `lineage_path` with the root table's name.

### Step 3: Recursive Member — Step Forward One Hop at a Time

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

* **`UNION ALL`:** Appends newly discovered rows onto the results without throwing away rows from earlier steps.
* **`JOIN lineage_tree lt ON tl.upstream_table = lt.table_name`:** This is the "recursion." `lineage_tree` (`lt`) refers to the CTE itself—specifically the rows found in the **previous step**. It finds any `table_lineage` row (`tl`) whose `upstream_table` matches a `table_name` we already reached.
* **`lt.hop_level + 1`:** Adds `1` to the previous step's `hop_level` so you can see how many steps deep each table is.
* **`lt.lineage_path || ' -> ' || tl.downstream_table`:** Uses `||` to glue strings together, building a human-readable trail like `raw_orders -> stg_orders -> int_order_items`.
* **When does it stop?** Automatically, as soon as a step finds **0 matching downstream tables**.

### Step 4: Why Some Tables Appear More Than Once in the Output

* `fct_customer_revenue` gets data from **two** places: `stg_customers` (along the customer path) and `int_order_items` (along the orders path).
* Because `rpt_exec_kpis` sits downstream of `fct_customer_revenue`, it shows up along **both** routes—one at `hop_level = 3` and one at `hop_level = 4`.
* In data engineering, seeing **every path** is super helpful during **impact analysis** and **debugging**: if `raw_orders` has bad data, you can trace every route it takes to reach `rpt_exec_kpis`.

---

## How to Run This Lab in DuckDB (Windows Command Prompt)

1. Open Command Prompt and go to the Week 4 folder:
```cmd
cd C:\Projects\sql-data-engineering-mastery\week4_recursive_ctes

```


2. Start DuckDB with a local database file for Week 4:
```cmd
..\duckdb.exe week4_practice.duckdb

```


3. Inside the DuckDB prompt (`week4_practice D`), execute the SQL file:
```sql
.read week4_lab.sql

```


4. Exit DuckDB when you're done so the database file lock is released:
```sql
.exit

```