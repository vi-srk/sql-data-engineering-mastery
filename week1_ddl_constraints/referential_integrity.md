# Referential Integrity in Data Engineering

## What Is Referential Integrity?

**Referential Integrity** is a database rule ensuring that relationships between tables stay valid and consistent—meaning a record in one table (the **child** table) cannot point to a non-existent record in another table (the **parent** table).

In SQL, referential integrity is built using two keys:
* **Primary Key (`PRIMARY KEY`):** Uniquely identifies each row in the **parent** table (e.g., `customers.customer_id`).
* **Foreign Key (`FOREIGN KEY`):** A column in the **child** table that points back to the parent table's Primary Key (e.g., `raw_orders.customer_id`).

---

## Why Referential Integrity Matters in Data Pipelines

Without referential integrity, pipelines allow **orphan records**—rows in a child table whose parent ID does not exist anywhere in the master table (for example, an order assigned to `customer_id = 999` when no such customer exists).

### 3 Real-World Problems Orphan Records Cause
1. **Silent Data Loss in Dashboards:** When an analyst runs an `INNER JOIN` between `orders` and `customers` to build a revenue dashboard, orphan orders fail to match any customer and **silently disappear**, causing reports to undercount company revenue.
2. **Broken Downstream Transformations:** Downstream aggregations, customer lifetime value (LTV) calculations, and machine learning features produce `NULL` values or skewed metrics when parent lookups fail.
3. **Corrupted Deletions:** If a user account is deleted from `customers` without cleaning up or handling their historical orders, the database is left in an inconsistent half-deleted state.

---

## How Referential Integrity Works in SQL (DuckDB Example)

Consider a classic e-commerce ingestion pipeline with a parent `customers` table and a child `raw_orders` table:

```sql
-- 1. Parent Table: Master list of valid customers
CREATE TABLE IF NOT EXISTS customers (
    customer_id INTEGER PRIMARY KEY,
    customer_email VARCHAR NOT NULL UNIQUE,
    signup_date DATE NOT NULL
);

-- 2. Child Table: Orders must belong to an existing customer
CREATE TABLE IF NOT EXISTS raw_orders (
    order_id INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL,
    order_timestamp TIMESTAMP NOT NULL,
    status VARCHAR CHECK (status IN ('PENDING', 'PROCESSING', 'COMPLETED', 'CANCELLED')),
    amount DECIMAL(10, 2) CHECK (amount >= 0.00),
    FOREIGN KEY (customer_id) REFERENCES customers(customer_id)
);

-- 3. Seed valid parent records first
INSERT OR IGNORE INTO customers VALUES
    (1, 'alice@example.com', '2026-01-10'),
    (2, 'bob@example.com', '2026-02-14');

-- 4. Bulk load child records (enforces Foreign Key check on every row)
COPY raw_orders FROM 'orders.csv' (AUTO_DETECT TRUE, HEADER TRUE);
```

### Step-by-Step Enforcement
1. **Load Order Matters:** `customers` must be created and populated **before** `raw_orders`. If you load `raw_orders` while `customers` is empty, every single order will fail validation.
2. **Valid Insert (`customer_id = 1`):** DuckDB checks `customers`, finds Alice (`customer_id = 1`), and allows the order into `raw_orders`.
3. **Invalid Insert (`customer_id = 999`):** DuckDB checks `customers`, sees no `999`, and **immediately blocks the load** with a `Constraint Error: Violates foreign key constraint`.

---

## Handling Parent Updates & Deletes (`ON DELETE` / `ON UPDATE`)

When a parent row is deleted or its ID changes, SQL lets you define what happens to its child rows:

| Rule | Behavior | Best Use Case |
| :--- | :--- | :--- |
| **`RESTRICT` / `NO ACTION`** *(Default)* | Blocks deleting a parent row if any child rows still reference it. | Protecting financial/order history from accidental deletion. |
| **`CASCADE`** | Automatically deletes (or updates) all matching child rows when the parent is deleted. | Cleaning up temporary session logs or test user data. |
| **`SET NULL`** | Keeps the child row, but sets its foreign key column to `NULL`. | Retaining anonymous order metrics after a user exercises GDPR deletion rights. |

**Example:**
```sql
CREATE TABLE order_items (
    item_id INTEGER PRIMARY KEY,
    order_id INTEGER REFERENCES raw_orders(order_id) ON DELETE CASCADE
);
```

---

## Transactional Databases vs. Cloud Data Warehouses

A critical distinction every Data Engineer must know is how different database engines treat Foreign Keys:

| Environment | Examples | Enforces Foreign Keys? | How Data Engineers Handle It |
| :--- | :--- | :--- | :--- |
| **OLTP & Local Engines** | PostgreSQL, SQL Server, MySQL, DuckDB | **Yes** (Strictly enforced on every write) | Rely on `FOREIGN KEY` constraints and load parent tables before child tables. |
| **Cloud Data Warehouses** | Snowflake, BigQuery, Databricks, Redshift | **No** (Accepted in DDL for metadata/optimizer hints, but *not* enforced) | Checking constraints across billions of rows slows down bulk ingestion. Instead, engineers run automated post-load tests (e.g., `dbt` `relationships` tests) or `LEFT ANTI JOIN` checks. |

---

## How to Audit & Catch Orphan Records in SQL

When working in a cloud data warehouse where foreign keys are not enforced, run a **Left Anti Join** query to detect orphan records before exposing tables to BI dashboards:

```sql
-- Find any orders whose customer_id does not exist in the customers table
SELECT 
    o.order_id,
    o.customer_id AS missing_customer_id,
    o.order_timestamp,
    o.amount
FROM raw_orders o
LEFT JOIN customers c
    ON o.customer_id = c.customer_id
WHERE c.customer_id IS NULL;
```

* **0 rows returned:** Referential integrity is healthy.
* **1+ rows returned:** You have orphan records that should be quarantined in a Dead Letter Queue (DLQ) or flagged by an automated CI/data quality test.

---

## Key Takeaways
* **Referential Integrity** prevents orphan records by linking child `FOREIGN KEY` columns to parent `PRIMARY KEY` columns.
* **Always load parent tables before child tables** in relational pipelines.
* **In cloud warehouses (Snowflake, BigQuery, Databricks)**, enforce referential integrity through **automated data quality tests** rather than relying on database-level constraints.
