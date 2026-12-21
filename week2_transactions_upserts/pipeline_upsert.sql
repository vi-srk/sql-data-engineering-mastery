-- Real-World Pipeline Pattern: Staging Batch -> Atomic Transaction -> Idempotent Upsert

CREATE TABLE IF NOT EXISTS customers (
    customer_id INTEGER PRIMARY KEY,
    customer_email VARCHAR NOT NULL UNIQUE,
    status VARCHAR NOT NULL
);

CREATE TABLE IF NOT EXISTS orders (
    order_id INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL,
    amount DECIMAL(10, 2) CHECK (amount >= 0.00)
);

-- Temporary staging table for the current incoming batch
CREATE TEMP TABLE IF NOT EXISTS stg_orders (
    order_id INTEGER,
    customer_id INTEGER,
    amount DECIMAL(10, 2)
);

-- Clear any leftover rows from a previous run in the same session
DELETE FROM stg_orders;

-- In a real pipeline, Python/orchestrator loads incoming batch data into stg_orders;
-- here we seed a sample batch to test re-runs and updates
INSERT INTO stg_orders VALUES
    (2001, 1, 95.50),
    (2002, 1, 40.00);

-- Apply the staged batch in one atomic transaction
BEGIN;

INSERT INTO orders (order_id, customer_id, amount)
SELECT
    order_id,
    customer_id,
    amount
FROM stg_orders
ON CONFLICT (order_id) DO UPDATE SET
    customer_id = EXCLUDED.customer_id,
    amount = EXCLUDED.amount
WHERE orders.customer_id IS DISTINCT FROM EXCLUDED.customer_id
   OR orders.amount IS DISTINCT FROM EXCLUDED.amount;

COMMIT;

SELECT * FROM orders ORDER BY order_id;
