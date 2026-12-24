# Idempotent Upserts & `IS DISTINCT FROM` in Data Engineering

## What Is Idempotency?

**Idempotency** means an operation produces the exact same end result whether you run it **once** or run it **100 times**.

In data engineering, pipelines fail all the time—networks drop, cloud warehouses time out, and orchestrators (like Airflow or Dagster) automatically retry failed tasks. If a retry runs a non-idempotent script, it either crashes with duplicate key errors or silently inserts duplicate rows into your tables.

### Idempotent vs. Non-Idempotent Operations
* **Non-Idempotent (`INSERT INTO orders ...`):** Running the script twice either crashes with a `Primary Key Constraint Error` or creates duplicate orders that inflate revenue totals.
* **Idempotent (`INSERT ... ON CONFLICT DO UPDATE` / `MERGE`):** Running the script twice inserts new rows on the first run and safely updates (or skips) existing rows on the second run—leaving the table in the exact same state.

---

## How Idempotent Upserts Work (`ON CONFLICT` & `EXCLUDED`)

An **upsert** ("update" + "insert") checks whether a record's unique key already exists in the target table:
* **If the key does not exist:** Insert the new row.
* **If the key already exists:** Update the existing row with the incoming values.

### DuckDB & PostgreSQL Syntax
```sql
INSERT INTO orders (order_id, customer_id, amount)
SELECT order_id, customer_id, amount
FROM stg_orders
ON CONFLICT (order_id) DO UPDATE SET
    customer_id = EXCLUDED.customer_id,
    amount = EXCLUDED.amount;
```

* **`ON CONFLICT (order_id)`:** Tells the database which `PRIMARY KEY` or `UNIQUE` column to check for collisions.
* **`EXCLUDED`:** A special virtual table holding the **incoming candidate row** that failed to insert because its `order_id` already existed. Think of `orders.amount` as the *old value* already in the table, and `EXCLUDED.amount` as the *new value* arriving from staging.

---

## The Hidden Production Trap: Write Amplification

Even when an upsert produces the right final data, running `DO UPDATE SET` blindly on every matching row creates a major performance problem called **write amplification**:

1. **Unnecessary Disk & Memory Churn:** Suppose your daily batch loads 1,000,000 rows, and 995,000 of them haven't changed since yesterday. Without a filter, the database still rewrites all 995,000 unchanged rows on disk.
2. **MVCC & Copy-on-Write Overhead:** Modern databases (PostgreSQL, DuckDB) and cloud table formats (Delta Lake, Apache Iceberg) do not overwrite rows in place—they mark the old row as dead and write a brand-new row version. Blind updates bloat storage, trigger unnecessary vacuum/compaction jobs, and inflate cloud compute bills.

### The Solution: Skip No-Op Updates with a `WHERE` Guard
Add a `WHERE` clause to `DO UPDATE` so the database **only** writes to disk when at least one column actually changed:

```sql
INSERT INTO orders (order_id, customer_id, amount)
SELECT order_id, customer_id, amount
FROM stg_orders
ON CONFLICT (order_id) DO UPDATE SET
    customer_id = EXCLUDED.customer_id,
    amount = EXCLUDED.amount
WHERE orders.customer_id IS DISTINCT FROM EXCLUDED.customer_id
   OR orders.amount IS DISTINCT FROM EXCLUDED.amount;
```

---

## Why `IS DISTINCT FROM` Beats `<>` (The `NULL` Trap)

A common beginner mistake is writing `WHERE orders.amount <> EXCLUDED.amount` instead of `IS DISTINCT FROM`. In SQL, comparing anything to `NULL` with `=` or `<>` evaluates to `UNKNOWN` (which `WHERE` treats as `FALSE`), causing silent bugs:

| Old Value (`orders.amount`) | Incoming Value (`EXCLUDED.amount`) | `orders.amount <> EXCLUDED.amount` | `orders.amount IS DISTINCT FROM EXCLUDED.amount` | Should Row Update? |
| :--- | :--- | :--- | :--- | :--- |
| `100.00` | `150.00` | `TRUE` (Updates) | `TRUE` (Updates) | **Yes** (Value changed) |
| `100.00` | `100.00` | `FALSE` (Skips) | `FALSE` (Skips) | **No** (Identical) |
| `NULL` | `150.00` | `UNKNOWN` (**Bug: Skips!**) | `TRUE` (Updates) | **Yes** (`NULL` changed to `150.00`) |
| `150.00` | `NULL` | `UNKNOWN` (**Bug: Skips!**) | `TRUE` (Updates) | **Yes** (`150.00` changed to `NULL`) |
| `NULL` | `NULL` | `UNKNOWN` (Skips) | `FALSE` (Skips) | **No** (Both are `NULL`) |

* **Rule of Thumb:** `IS DISTINCT FROM` treats `NULL` as a normal, comparable value—making it 100% safe for change-detection guards in upserts.

---

## Cloud Warehouse Equivalents (`MERGE`)

While DuckDB, PostgreSQL, and SQLite use `INSERT ... ON CONFLICT`, cloud data warehouses and SQL Server use the ANSI **`MERGE`** statement with the same `IS DISTINCT FROM` guard:

```sql
-- Snowflake / Databricks / BigQuery / SQL Server 2022+
MERGE INTO orders AS target
USING stg_orders AS source
ON target.order_id = source.order_id
WHEN MATCHED AND (
    target.customer_id IS DISTINCT FROM source.customer_id OR
    target.amount IS DISTINCT FROM source.amount
) THEN
    UPDATE SET
        customer_id = source.customer_id,
        amount = source.amount
WHEN NOT MATCHED THEN
    INSERT (order_id, customer_id, amount)
    VALUES (source.order_id, source.customer_id, source.amount);
```

---

## Key Takeaways
* **Always design pipelines to be idempotent** so orchestrator retries and backfills never create duplicate records or crash.
* **Use `EXCLUDED`** in `ON CONFLICT` clauses to reference incoming values that collided with existing keys.
* **Guard updates with `IS DISTINCT FROM`** to prevent write amplification on unchanged rows while safely handling `NULL` transitions.
