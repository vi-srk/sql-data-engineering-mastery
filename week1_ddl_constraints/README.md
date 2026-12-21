# Week 1: Advanced DDL, Constraints, & Bulk Loading

## Overview
In data engineering, **DDL (Data Definition Language)** defines the tables, columns, and rules that act as a **schema-on-write contract**—the first line of defense before data enters a warehouse. This lab shows how to define strict schemas and constraints in DuckDB, seed reference data idempotently (safe to re-run with the same end state), and bulk-load CSV files while blocking bad records early.

## Code Breakdown (`week1_lab.sql`)

### 1. `customers` Table (Parent Table)
* `CREATE TABLE IF NOT EXISTS customers`: Creates the table only if missing so re-running the script doesn't error.
* `customer_id INTEGER PRIMARY KEY`: Uniquely identifies each customer and blocks duplicate IDs; acts as the parent key referenced by `raw_orders`.
* `customer_email VARCHAR NOT NULL UNIQUE`: Requires a non-null email string and enforces uniqueness across customers.
* `signup_date DATE NOT NULL`: Stores calendar dates and requires every customer record to have a signup date.

### 2. `raw_orders` Table (Child Table with Guardrails)
* `order_id INTEGER PRIMARY KEY`: Uniquely identifies each order.
* `customer_id INTEGER NOT NULL`: Links each order to a customer and cannot be omitted.
* `order_timestamp TIMESTAMP NOT NULL`: Captures exact date and time of the order.
* `status VARCHAR CHECK (status IN ('PENDING', 'PROCESSING', 'COMPLETED', 'CANCELLED'))`: Enforces an allowlist of valid states and rejects typos or unknown values.
* `amount DECIMAL(10, 2) CHECK (amount >= 0.00)`: Uses exact fixed-point decimal arithmetic instead of binary floating-point (avoiding rounding drift on money) and blocks negative amounts.
* `FOREIGN KEY (customer_id) REFERENCES customers(customer_id)`: Enforces **referential integrity**—orders cannot point to a `customer_id` that does not exist in `customers` (also remember load order: seed `customers` before loading `raw_orders`).

### 3. Seeding Parent Data Safely
* `INSERT OR IGNORE INTO customers VALUES ...`: Seeds `(1, 'alice@example.com', '2026-01-10')` and `(2, 'bob@example.com', '2026-02-14')` while skipping conflicting primary keys.
* **Trade-off vs. Week 2:** Unlike `ON CONFLICT DO UPDATE`, `INSERT OR IGNORE` silently drops conflicting rows—so it won't refresh changed emails or dates if a customer record updates.

### 4. Bulk Loading CSV Data into `raw_orders`
* `COPY raw_orders FROM 'orders.csv' (AUTO_DETECT TRUE, HEADER TRUE);`: Batch-loads `orders.csv` using the first row as headers while still enforcing column types and `CHECK` / `FOREIGN KEY` constraints.
* **Production caveat:** `AUTO_DETECT TRUE` is convenient for local labs, whereas production pipelines usually declare explicit schemas/types up front so an unexpected CSV column or type shift fails loudly instead of guessing.

## How to Run
1. Open Command Prompt in `week1_ddl_constraints` (or adjust paths from `C:\Projects\sql-data-engineering-mastery`).
2. Start DuckDB with a persistent database file:
   ```cmd
   ..\duckdb.exe week1_practice.duckdb
   ```
3. Load and run the lab script:
   ```sql
   .read week1_lab.sql
   ```
4. Test invalid `INSERT` statements (negative `amount`, invalid `status`, missing `customer_id`) to confirm constraint errors, then run `.exit` to release the file lock.