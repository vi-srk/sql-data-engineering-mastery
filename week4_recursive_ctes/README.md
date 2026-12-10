# Week 4: Recursive CTEs — Graph Traversal & Hierarchical Lineage

## Big Picture: What Are Graph Traversal & Hierarchical Lineage?

### 1. Graph Traversal (Walking Connected Nodes Step by Step)
In data engineering, many relationships aren't flat lists—they are **graphs** made of **nodes** (things like tables, employees, product categories, or user accounts) and **edges** (connections between them, like *"Table A feeds Table B"* or *"Employee B reports to Employee A"*).

* **Hierarchical data (a tree):** Each child has one parent above it, branching downward (for example, a company org chart, nested folders, or product categories).
* **Directed graph (a one-way network):** Connections point in a specific direction (`A -> B`), and a node can sometimes have multiple parents (for example, a sales table fed by both an `orders` table and a `customers` table).
* **Graph traversal:** The process of starting at one or more nodes and following connected edges step by step—discovering neighbors, then their neighbors, and so on—until you reach the end of the chain or hit a limit.

### 2. Hierarchical Lineage (Tracing Where Data Comes From & Goes)
**Data lineage** is the trail showing how data moves and transforms over time: where a field or table originates, what transformations touch it, and which downstream tables or dashboards depend on it. **Hierarchical lineage** looks at that dependency chain across levels/hops—from early upstream sources down through intermediate transformations to final outputs.

---

## Why We Use Recursive CTEs for This

A standard `JOIN` only looks across a **fixed number of steps** you write by hand. If a pipeline has 3 hops today and someone adds a 5th transformation step next month, a fixed `JOIN` query won't see the new depth unless you rewrite the SQL.

A **recursive CTE** (`WITH RECURSIVE`) solves **variable-depth traversal** directly inside SQL:
* It starts with a seed set of rows (**anchor member**).
* It repeatedly joins back to its own previous results to step one level deeper (**recursive member**).
* It stops automatically when a step produces no new rows (or when you add a safety guard like a max depth or cycle check).

---

## Where This Fits in an ETL / ELT Pipeline

In ETL (Extract, Transform, Load) and ELT (Extract, Load, Transform) pipelines, lineage and recursive traversal show up in two main ways:

* **Metadata & catalog / governance layer (across Extract, Transform, and Load):** Lineage tracks which source tables are extracted, how staging/warehouse models transform them, and which BI dashboards or ML models consume the final tables.
* **Transformation & reporting layer (SQL / `dbt` / warehouse models):** Engineers use recursive CTEs during **transform** or **analytics/metadata** steps to flatten hierarchies (like org charts, categories, or account trees), roll up parent-child metrics, or build dependency/impact views before data is queried downstream.

---

## Real-World Data Engineering Use Cases

* **Incident root-cause & impact analysis:** An upstream ingestion job fails or delivers bad data—recursive lineage shows every downstream staging, fact, and executive report table that could be affected (and in what order to backfill or re-run them).
* **Schema change & deprecation safety:** Before renaming or dropping a column or table, you check all downstream consumers so you don't silently break a dashboard or model.
* **Compliance & PII auditing:** Security or privacy teams trace where sensitive fields (like emails, addresses, or payment IDs) enter the warehouse and which downstream tables expose them.
* **Org charts, category trees & rollups:** Flattening nested employee hierarchies, product category trees, or multi-level assemblies/bills of materials so BI tools can filter or roll up totals cleanly.
* **Dependency & execution ordering:** Walking task or model dependencies to see multi-hop chains and spot circular references (`A -> B -> A`) before they cause infinite loops or broken DAGs.

---

## What We Are Going to Do in This Lab
Now that you have the big picture, in this lab we build a small `table_lineage` dependency table in DuckDB and use `WITH RECURSIVE` to trace how data flows step by step—from `'ROOT'` source tables (`raw_customers`, `raw_orders`) through staging, intermediate, and fact tables all the way to `rpt_exec_kpis`, recording both `hop_level` and the full `lineage_path` along the way.

## Overview: What We Are Going to Do in This Lab
In this lab, we build a small **data lineage** table in DuckDB and write a **recursive CTE** (`WITH RECURSIVE`) to trace how data flows step by step—from raw source tables all the way to a final executive report.

If you are brand new to data engineering, don't worry about the big words in the title yet:
* **CTE (Common Table Expression):** A temporary named result set you define with `WITH ... AS (...)` so a complex query is easier to read and build in stages.
* **Recursive CTE (`WITH RECURSIVE`):** A special CTE that can **refer to itself** so SQL can walk through connected rows step by step until there are no new rows left to find.
* **Data Lineage:** Tracking where data comes from (**upstream**), how it is transformed, and where it goes (**downstream**).
* **Graph / Hierarchy:** Connected items where one row points to another—like a family tree, an org chart, or a chain of SQL tables feeding one another.

---

## Why Standard `JOIN`s Aren't Enough (With a Simple Example)

### Example 1: An Org Chart ("Who Reports to Whom?")
Imagine an `employees` table where each person lists their `manager_id` (which points to their manager's `employee_id` in the same table):

| `employee_id` | `name` | `manager_id` |
| :--- | :--- | :--- |
| `1` | `Alice` | `NULL` *(CEO — no manager above her)* |
| `2` | `Bob` | `1` *(reports to Alice)* |
| `3` | `Carla` | `2` *(reports to Bob)* |
| `4` | `David` | `3` *(reports to Carla)* |

If you try to print the full reporting chain with normal self-`JOIN`s, you have to hardcode how many levels deep to look:

* **1 `JOIN` (only reaches 1 level down — `Alice -> Bob`):**
  ```sql
  SELECT
      e1.name AS top_manager,
      e2.name AS direct_report
  FROM employees e1
  JOIN employees e2
      ON e1.employee_id = e2.manager_id
  WHERE e1.manager_id IS NULL;
  ```
  *Result:* Shows `Alice` and `Bob`, and stops there—Carla and David are invisible.

* **2 `JOIN`s (only reaches 2 levels down — `Alice -> Bob -> Carla`):**
  ```sql
  SELECT
      e1.name AS level_0_ceo,
      e2.name AS level_1_report,
      e3.name AS level_2_report
  FROM employees e1
  LEFT JOIN employees e2
      ON e1.employee_id = e2.manager_id
  LEFT JOIN employees e3
      ON e2.employee_id = e3.manager_id
  WHERE e1.manager_id IS NULL;
  ```
  *Result:* Reaches `Carla`, but still misses `David` (level 3). Every extra level requires editing the SQL to add another `LEFT JOIN` and another output column.
* If a new person joins **5 levels** down tomorrow, a query written with 2 `JOIN`s misses them unless you manually edit the SQL.

### Example 2: Data Pipelines Have Varying Depths Too
In a data warehouse, data rarely lands in one jump. A single table might take **1 hop** from source to use, while a business report might take **4 or more hops** across multiple transformations. If a new step gets added in the middle later, you shouldn't have to rewrite your query from scratch.

A **recursive CTE** handles this by repeating the same simple loop automatically:
1. **Start at the beginning (Anchor):** Grab the starting tables (such as `raw_orders` and `raw_customers`).
2. **Take one step forward (Recursive step):** Find tables that directly depend on the tables you just found (such as `stg_orders`).
3. **Repeat until nothing new is found:** Keep stepping forward (`int_order_items` -> `fct_customer_revenue` -> `rpt_exec_kpis`) until a pass returns **0 new rows**, then stop.

---

## What Each Table and Pipeline Layer Means

### 1. The Lineage Mapping Table (`table_lineage`)
Notice that `table_lineage` does **not** store actual customer names, order totals, or revenue numbers. Instead, it stores **metadata** (information *about* your tables)—specifically, a map of which table feeds which table:
* `upstream_table`: The **parent / source** table that supplies data *into* a step (where the data flows *from*).
* `downstream_table`: The **child / target** table created *from* that input (where the data flows *to*).

Because every arrow has a clear direction (`upstream_table -> downstream_table`), data engineers call this a **directed graph**.

### 2. What Each Pipeline Layer Means in Data Engineering
In layered data warehouses and `dbt`-style projects, table name prefixes tell you what stage the data is in:

| Table Name | Layer | What It Means in Plain English |
| :--- | :--- | :--- |
| `raw_customers`, `raw_orders` | **Raw / Landing** | Untouched source data pulled from external systems (like an app database, checkout service, or CRM). Marked as `'ROOT'` starting points in this lab. |
| `stg_customers`, `stg_orders` | **Staging** | Lightly cleaned data—consistent column names, proper data types (like dates and numbers), and basic deduplication—without heavy business logic yet. |
| `int_order_items` | **Intermediate** | A helper step that shapes or joins staging data (such as preparing order-item details) before building final business tables. |
| `fct_customer_revenue` | **Fact** | A core business table measuring events or metrics (here, customer revenue) by combining multiple upstream inputs (`int_order_items` and `stg_customers`). |
| `rpt_exec_kpis` | **Reporting / Mart** | A clean summary table built specifically for dashboards or leadership KPIs. |

---

## How the Code Works (`week4_lab.sql`)

### Step 1: Create a Clean Table & Insert Sample Lineage Edges
```sql
DROP TABLE IF EXISTS table_lineage;

CREATE TABLE table_lineage (
    downstream_table VARCHAR NOT NULL,
    upstream_table VARCHAR NOT NULL,
    PRIMARY KEY (downstream_table, upstream_table)
);
```
What each piece does:
* **`DROP TABLE IF EXISTS` + `CREATE TABLE`:** Deletes any old version of `table_lineage` first and creates a fresh one. That way, if you change columns or re-run the script, you never get stuck with an outdated table schema.
* **`VARCHAR`:** Text/string data type in DuckDB for table names.
* **`PRIMARY KEY (downstream_table, upstream_table)`:** A **composite primary key** (two columns together form the unique ID). It stops you from inserting the exact same `downstream_table` + `upstream_table` pair twice, while still allowing `fct_customer_revenue` to have **two** different upstream parents (`int_order_items` and `stg_customers`).
* **Why `'ROOT'` instead of `NULL`?** In SQL, any column inside a `PRIMARY KEY` cannot be `NULL`. Using `'ROOT'` gives top-level source tables (`raw_customers` and `raw_orders`) an explicit, readable marker meaning *"no upstream parent table in our lineage graph."*
* **`INSERT OR IGNORE INTO ... VALUES (...)`:** Loads our sample pipeline links. `OR IGNORE` is a DuckDB safeguard so re-running the insert won't fail if a row with the same primary key already exists.

---

### Step 2: The Anchor Member — Where the Walk Begins (`hop_level = 0`)
```sql
WITH RECURSIVE lineage_tree AS (
    -- 1. Anchor member
    SELECT
        downstream_table AS table_name,
        upstream_table,
        0 AS hop_level,
        downstream_table AS lineage_path
    FROM table_lineage
    WHERE upstream_table = 'ROOT'
```
What each piece does:
* **`WITH RECURSIVE lineage_tree AS (...)`:** Declares a recursive CTE named `lineage_tree`.
* **Anchor member (`WHERE upstream_table = 'ROOT'`):** Runs **only once** at the very start to grab the starting tables (`raw_customers` and `raw_orders`).
* **`0 AS hop_level`:** Marks starting tables as `0` transformation hops away from the start.
* **`downstream_table AS lineage_path`:** Starts the path string with the starting table's name (for example, `'raw_orders'`).

---

### Step 3: The Recursive Member — Stepping Forward One Hop at a Time
```sql
    UNION ALL

    -- 2. Recursive member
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
What each piece does:
* **`UNION ALL`:** Stacks the rows from each step together without deleting duplicate paths.
* **`FROM table_lineage tl JOIN lineage_tree lt ON tl.upstream_table = lt.table_name`:** This is the heart of recursion. `lt` points to `lineage_tree` (specifically the rows produced in the **previous** step). It looks for rows in `table_lineage` (`tl`) whose `upstream_table` equals a `table_name` we just reached.
* **`lt.hop_level + 1 AS hop_level`:** Each new step adds `1` to the previous `hop_level` (`0 -> 1 -> 2 -> ...`).
* **`lt.lineage_path || ' -> ' || tl.downstream_table`:** `||` concatenates (joins) text in SQL. It extends the path string so you can read the full journey, such as `raw_orders -> stg_orders -> int_order_items`.
* **Automatic stop condition:** DuckDB keeps running the recursive member until a pass finds **0 matching rows**.

---

### Step 4: Tracing the Loop Step by Step (Mental Model)
Watching how the rows appear across iterations makes `WITH RECURSIVE` much easier to visualize:

1. **Start (Anchor, `hop_level = 0`):** Finds `raw_customers` and `raw_orders`.
2. **Pass 1 (`hop_level = 1`):** Matches rows where `upstream_table` is `raw_customers` or `raw_orders` -> finds `stg_customers` and `stg_orders`.
3. **Pass 2 (`hop_level = 2`):** Matches rows where `upstream_table` is `stg_customers` or `stg_orders` -> finds `fct_customer_revenue` (from `stg_customers`) and `int_order_items` (from `stg_orders`).
4. **Pass 3 (`hop_level = 3`):** Matches rows where `upstream_table` is in Pass 2 -> finds `rpt_exec_kpis` (via `fct_customer_revenue` from the customers branch) and `fct_customer_revenue` (via `int_order_items` from the orders branch).
5. **Pass 4 (`hop_level = 4`):** Matches `fct_customer_revenue` from the orders branch -> finds `rpt_exec_kpis` along that second path (`raw_orders -> stg_orders -> int_order_items -> fct_customer_revenue -> rpt_exec_kpis`).
6. **Next pass:** No new downstream matches exist -> recursion stops!

### Why Do `fct_customer_revenue` and `rpt_exec_kpis` Show Up More Than Once?
Because `fct_customer_revenue` depends on **both** `stg_customers` and `int_order_items`, there are **two distinct paths** from raw data to `rpt_exec_kpis`. Keeping every path (`UNION ALL`) is genuinely useful in data engineering: if `raw_orders` has bad data, you can see **every** downstream route affected.

---

## Common Beginner Gotchas in This Lab
* **Running `.read` in Windows `cmd` vs. DuckDB:** `.read week4_lab.sql` is a **DuckDB dot-command**, not a Windows Command Prompt command. Start `duckdb.exe` first so your prompt shows `week4_practice D`, then run `.read week4_lab.sql`.
* **Database file locks:** While `duckdb.exe` is open on `week4_practice.duckdb`, Windows locks the database file. Run `.exit` inside DuckDB when you're finished.
* **Circular dependencies (loops):** A lineage graph should be acyclic (no `A -> B -> A`). If a cycle ever exists in real data without a guard, a recursive CTE can loop infinitely—a great topic to test once you're comfortable with basic traversal.

---

## How to Run This Lab in DuckDB (Windows Command Prompt)

1. Navigate to the Week 4 folder:
   ```cmd
   cd C:\Projects\sql-data-engineering-mastery\week4_recursive_ctes
   ```
2. Open DuckDB with a Week 4 database file:
   ```cmd
   ..\duckdb.exe week4_practice.duckdb
   ```
3. Run the lab script inside DuckDB:
   ```sql
   .read week4_lab.sql
   ```
4. Exit DuckDB when done:
   ```sql
   .exit
   ```

---
