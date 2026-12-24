# Week 2: Transactions, Idempotent Upserts, & Concurrency

## Introduction
In Week 1, you set up table rules and loaded data so bad records wouldn't slip in. In real data engineering, though, pipelines rarely run in a clean vacuum: scripts crash mid-batch, orchestrators retry failed tasks, and two processes can try to touch the same database at once.

In this lab, you practice keeping data consistent under failure and retries:

* **Transactions (`BEGIN`, `COMMIT`, `ROLLBACK`):** Group multiple writes into one atomic (all-or-nothing) unit so a mid-run error doesn't leave half-applied data.
* **Idempotent Upserts (`INSERT ... ON CONFLICT DO UPDATE`):** Make loads safe to re-run (idempotent—same end state whether run once or retried) so duplicate keys update or stay put instead of crashing.
* **Concurrency & File Locks:** Understand single-writer locks on local `.duckdb` files and why overlapping schedules cause errors.

---

## Deep-Dive Notes
* [Idempotent Upserts & `IS DISTINCT FROM` in Data Engineering](./idempotency_is_distinct_from.md) — How `ON CONFLICT` and `EXCLUDED` prevent duplicate loads, why `IS DISTINCT FROM` avoids write amplification and `NULL` traps, and how cloud warehouses handle `MERGE`.

---

## What We Built (`week2_lab.sql` & `pipeline_upsert.sql`)

### 1. Creating the Tables (`customers` and `orders`)
* **`customers`:** Stores each customer's ID, unique email, and status.
* **`orders`:** Stores each order's ID, owning `customer_id`, and `amount` (guarded by `CHECK (amount >= 0.00)`).

### 2. Transactions: All-or-Nothing Changes (`BEGIN`, `COMMIT`, `ROLLBACK`)
`week2_lab.sql` includes two teaching blocks—one that fails and rolls back, and one valid batch that commits:

* **`BEGIN;`:** Starts a transaction boundary so changes aren't permanently published yet.
* **`ROLLBACK;`:** Discards statements since `BEGIN;` when an error occurs (such as a negative amount).
* **`COMMIT;`:** Persists all statements in the transaction together once every check passes.

### 3. Idempotent Upserts: Safe to Re-Run (`INSERT ... ON CONFLICT DO UPDATE`)
Retries after timeouts or duplicate deliveries are normal in ETL/ELT. A plain `INSERT` on an existing `order_id` fails with a primary-key conflict.

* **`ON CONFLICT (order_id) DO UPDATE SET ...`:** Routes collisions into an update instead of aborting.
* **`EXCLUDED.customer_id` and `EXCLUDED.amount`:** Refer to the incoming candidate row from the `INSERT` statement that collided.
* **Practical caveat:** Even when idempotent in final state, updating rows that didn't change can cause extra churn/write amplification (especially in MVCC or copy-on-write engines). In production, teams add a `WHERE` guard using `IS DISTINCT FROM` (which handles `NULL`s safely) to skip no-op rewrites.

### 4. Concurrency & File Locks
* A local `.duckdb` file enforces single-writer access. If `duckdb.exe` (or another script) already holds the file open, a second writer can hit an `IO Error`.
* **Takeaway:** Avoid overlapping writes to the same local database file; serialize jobs or coordinate schedules.

### 5. Real-World Pipeline Pattern (`pipeline_upsert.sql`)
Production batch SQL usually avoids hardcoded `VALUES` seeds and separate test rollbacks, favoring:

* **Staging table (`stg_orders`):** Temporary landing area for the current batch before merging.
* **Atomic transaction (`BEGIN; ... COMMIT;`):** Applies the batch together or rolls back on failure.
* **Set-based upsert (`INSERT ... SELECT ... ON CONFLICT`):** Merges staged rows cleanly on retries.

---

## How to Run
1. Open Command Prompt in `week2_transactions_upserts` (or run from the repo root `C:\Projects\sql-data-engineering-mastery`).
2. Start DuckDB against your database file (adjust the relative path if `duckdb.exe` is in the repo root):
   ```cmd
   ..\duckdb.exe week2_practice.duckdb
   ```
3. Run `.read week2_lab.sql` (or `.read pipeline_upsert.sql`), verify the output, and run `.exit` so the file lock is released.
