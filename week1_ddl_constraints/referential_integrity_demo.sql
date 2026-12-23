-- ============================================================================
-- Referential Integrity, Data Erasure, & Cascading Deletes Demo
-- ============================================================================
-- PART 1: Basic Referential Integrity & Orphan Detection (DuckDB / Standard SQL)

DROP TABLE IF EXISTS raw_orders;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
customer_id INTEGER PRIMARY KEY,
customer_email VARCHAR(100) NOT NULL UNIQUE,
signup_date DATE NOT NULL
);

CREATE TABLE raw_orders (
order_id INTEGER PRIMARY KEY,
customer_id INTEGER NOT NULL,
order_timestamp TIMESTAMP NOT NULL,
status VARCHAR(20) CHECK (status IN ('PENDING', 'PROCESSING', 'COMPLETED', 'CANCELLED')),
amount DECIMAL(10, 2) CHECK (amount >= 0.00),
FOREIGN KEY (customer_id) REFERENCES customers(customer_id)
);

-- Seed valid parent records first

INSERT INTO customers VALUES

(1, 'alice@example.com', '2026-01-10'),
(2, 'bob@example.com', '2026-02-14');
-- Valid insert (succeeds because customer_id 1 exists)

INSERT INTO raw_orders VALUES

(101, 1, '2026-01-15 10:30:00', 'COMPLETED', 150.00);

-- Invalid insert (uncommenting below fails with Foreign Key Constraint Error)
-- INSERT INTO raw_orders VALUES (102, 999, '2026-01-16 11:00:00', 'PENDING', 50.00);
-- Orphan Record Audit Query (used in cloud warehouses without enforced FKs)

SELECT
o.order_id,
o.customer_id AS missing_customer_id,
o.order_timestamp,
o.amount
FROM raw_orders o
LEFT JOIN customers c
ON o.customer_id = c.customer_id
WHERE c.customer_id IS NULL;

-- PART 2: Personal Data Erasure (GDPR / PIPEDA) via ON DELETE SET NULL
-- (Supported in PostgreSQL, SQL Server, and MySQL)

DROP TABLE IF EXISTS orders_gdpr;
DROP TABLE IF EXISTS customers_gdpr;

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

-- Delete Alice: personal record is removed, order 101 stays with customer_id = NULL

DELETE FROM customers_gdpr WHERE customer_id = 1;

SELECT * FROM customers_gdpr; -- Empty
SELECT * FROM orders_gdpr;    -- Order 101 remains with customer_id = NULL

-- Alternative Option B: Scrubbing PII in-place without deleting the row
-- UPDATE customers_gdpr
-- SET customer_email = 'deleted_' || customer_id || '@anonymized.local'
-- WHERE customer_id = 1;

-- PART 3: Automatic Child Deletion via ON DELETE CASCADE
-- (Best for temporary/non-financial data like shopping carts or sessions)

DROP TABLE IF EXISTS shopping_cart;
DROP TABLE IF EXISTS customers_cascade;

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
INSERT INTO shopping_cart VALUES
(501, 1, 'Mountain Bike'),
(502, 1, 'Helmet');

-- Delete Alice: cart items 501 and 502 are automatically deleted too

DELETE FROM customers_cascade WHERE customer_id = 1;

SELECT * FROM customers_cascade; -- Empty
SELECT * FROM shopping_cart;     -- Empty