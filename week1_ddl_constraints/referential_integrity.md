# Referential Integrity, Data Erasure & Cascading Deletes

> **Runnable SQL Script:** See [`referential_integrity_demo.sql`](./referential_integrity_demo.sql) for all examples in this guide.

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

## Handling Customer Deletions in Data Engineering

When a customer deletes their account, **you rarely want to delete their financial order history**, because doing so alters past revenue totals. Data engineers handle parent deletions in one of three ways:

| Method | What Happens to `customers` Row | What Happens to Child Row (`orders` / `cart`) | Best Use Case |
| :--- | :--- | :--- | :--- |
| **`RESTRICT` / `NO ACTION`** *(Default)* | Deletion is blocked if child rows exist. | Remains untouched. | Protecting core financial/order tables from accidental deletes. |
| **`ON DELETE SET NULL`** | Permanently deleted (or PII scrubbed). | Kept, with `customer_id` changed to `NULL`. | **Personal data erasure (GDPR / PIPEDA)** while keeping revenue totals accurate. |
| **`ON DELETE CASCADE`** | Permanently deleted. | Permanently deleted automatically. | Temporary/non-financial data like **shopping carts** or **login sessions**. |

### 1. Personal Data Erasure (`ON DELETE SET NULL` vs. In-Place Scrubbing)

When a user requests privacy erasure, remove their personal identity while keeping their order dollar amounts intact:

```sql
CREATE TABLE customers_gdpr (
    customer_id INT PRIMARY KEY,
    customer_email VARCHAR(100) NOT NULL
);

-- Note: customer_id must allow NULL so historical orders survive erasure
CREATE TABLE orders_gdpr (
    order_id INT PRIMARY KEY,
    customer_id INT,
    amount DECIMAL(10, 2),
    FOREIGN KEY (customer_id) 
        REFERENCES customers_gdpr(customer_id) 
        ON DELETE SET NULL
);

INSERT INTO customers_gdpr VALUES (1, 'alice@example.com');
INSERT INTO orders_gdpr VALUES (101, 1, 150.00);

-- Delete Alice: her personal record is erased, and order 101 stays with customer_id = NULL
DELETE FROM customers_gdpr WHERE customer_id = 1;
```

**Alternative (In-Place PII Scrubbing):** Many analytics teams overwrite personal columns instead of deleting the row so downstream joins never break:
```sql
UPDATE customers_gdpr
SET customer_email = 'deleted_' || customer_id || '@anonymized.local'
WHERE customer_id = 1;
```

### 2. Automatic Child Deletion (`ON DELETE CASCADE`)

Use `ON DELETE CASCADE` only when child records have zero standalone business value without the parent:

```sql
CREATE TABLE customers_cascade (
    customer_id INT PRIMARY KEY,
    customer_email VARCHAR(100) NOT NULL
);

CREATE TABLE shopping_cart (
    cart_item_id INT PRIMARY KEY,
    customer_id INT NOT NULL,
    product_name VARCHAR(100),
    FOREIGN KEY (customer_id) 
        REFERENCES customers_cascade(customer_id) 
        ON DELETE CASCADE
);

INSERT INTO customers_cascade VALUES (1, 'alice@example.com');
INSERT INTO shopping_cart VALUES (501, 1, 'Mountain Bike'), (502, 1, 'Helmet');

-- Delete Alice: cart items 501 and 502 are automatically deleted too
DELETE FROM customers_cascade WHERE customer_id = 1;
```

---

## Transactional Databases vs. Cloud Data Warehouses

| Environment | Examples | Enforces Foreign Keys? | How Data Engineers Handle It |
| :--- | :--- | :--- | :--- |
| **OLTP & Local Engines** | PostgreSQL, SQL Server, MySQL, DuckDB | **Yes** (Strictly enforced on every write) | Rely on `FOREIGN KEY` constraints and load parent tables before child tables. |
| **Cloud Data Warehouses** | Snowflake, BigQuery, Databricks, Redshift | **No** (Accepted in DDL for metadata/optimizer hints, but *not* enforced) | Checking constraints across billions of rows slows down bulk ingestion. Engineers run automated post-load tests (e.g., `dbt` `relationships` tests) or `LEFT ANTI JOIN` checks. |

---

## How to Audit & Catch Orphan Records in SQL

In cloud warehouses where foreign keys are not enforced, run a **Left Anti Join** query to catch orphan records before exposing tables to BI dashboards:

```sql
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
* **1+ rows returned:** Orphan records detected—route them to a Dead Letter Queue (DLQ) or fail the pipeline check.

---

## Key Takeaways
* **Referential Integrity** prevents orphan records by linking child `FOREIGN KEY` columns to parent `PRIMARY KEY` columns.
* **Never hard-delete customer orders** when erasing personal data—use `ON DELETE SET NULL` or in-place PII scrubbing so financial reports remain accurate.
* **Reserve `ON DELETE CASCADE`** for transient data like shopping carts, session tokens, or test records.
* **In cloud warehouses (Snowflake, BigQuery, Databricks)**, enforce referential integrity through **automated data quality tests** rather than database constraints.
