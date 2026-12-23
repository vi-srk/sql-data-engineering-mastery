## Big Picture: What Are Advanced DDL, Constraints, & Bulk Loading?

Before a single dashboard or machine learning model can be trusted, the data has to be clean. This lab teaches the three building blocks that protect a data warehouse at the front door.

### 1. DDL (Data Definition Language) — The Blueprint
* **What it is:** The subset of SQL used to **build and shape containers** for data (`CREATE TABLE`, `ALTER TABLE`, `DROP TABLE`), rather than querying the rows inside them.
* **Analogy:** Think of building a spreadsheet or a filing cabinet *before* putting any papers in it—you decide the exact column names, what kind of information goes in each column (text, whole number, date, dollar amount), and which fields are mandatory.
* **Why "Advanced" DDL matters:** Anyone can create a table where every column is loose text. In data engineering, **schema-on-write** means you enforce exact types and structure *the moment data enters the table*—catching problems immediately instead of months later when a revenue report breaks.

### 2. Constraints — The Automatic Bouncers
Constraints are rules attached directly to your table schema. If an incoming row breaks a rule, the database rejects it automatically:

| Constraint | Plain-English Meaning | What It Prevents |
| :--- | :--- | :--- |
| `PRIMARY KEY` | A unique, non-empty ID for every row | Duplicate records (e.g., two orders with `order_id = 101`) |
| `NOT NULL` | This column cannot be left blank | Missing critical values (like an order with no customer or timestamp) |
| `UNIQUE` | No two rows can share the same value | Two customer accounts accidentally registering the same email |
| `CHECK` | A custom rule every row must pass | Impossible values (like `amount = -50.00` or a typo like `'COMPLETD'`) |
| `FOREIGN KEY` | This ID must already exist in another ("parent") table | **Orphan records**—an order pointing to a `customer_id` that doesn't exist |

* **Why this matters in pipelines:** Without constraints, bad upstream data silently poisons downstream tables (**garbage in, garbage out**). Enforcing **referential integrity** (`FOREIGN KEY`) guarantees every order links back to a real customer.

### Referential Integrity (Why `PRIMARY KEY` + `FOREIGN KEY` Matter)
**Referential integrity** is a relational rule ensuring relationships between tables stay valid—meaning a record in one table cannot reference a non-existent record in another. In SQL, it is enforced using **Primary Keys** (parent identity) and **Foreign Keys** (child reference).

Using this lab's `customers` (parent) and `raw_orders` (child) tables:
* **Blocks invalid inserts:** Attempting to load an order for a `customer_id` that does not exist in `customers` fails with a foreign-key constraint error instead of creating an **orphan record**.
* **Protects parent deletes and updates:** Deleting or altering a parent customer who still has child orders is blocked unless you explicitly define a referential action (in SQL engines that support them, such as `ON DELETE CASCADE` or `ON DELETE SET NULL`).

#### Why Data Engineers Care
* **Prevents silent data loss in `INNER JOIN`s:** Orphan keys in an orders table get dropped when joined to a customer dimension, quietly under-reporting revenue in BI dashboards.
* **Cloud warehouse caveat:** Modern MPP/cloud warehouses (such as Snowflake, BigQuery, and Databricks) often treat declared foreign keys as informational/metadata rather than enforcing them on every bulk write for throughput reasons. Teams therefore pair DDL with post-load relationship checks (for example, automated `relationships` tests in a `dbt` layer).

### 3. Bulk Loading — Moving Data at Scale
* **What it is:** Reading an entire file (like `orders.csv`) into a table in one high-speed batch command (`COPY raw_orders FROM 'orders.csv' ...`) rather than running thousands of individual `INSERT` statements one row at a time.
* **Why it matters:** Single-row `INSERT`s carry heavy overhead (parsing, logging, and committing one row at a time). Bulk loading streams large batches efficiently while **still checking every data type and constraint**.
* **Local lab vs. production:**
  * In this DuckDB lab, `AUTO_DETECT TRUE` is convenient because it inspects the CSV headers and delimiters for you.
  * In production pipelines, engineers usually pin **explicit schemas and types** up front so that if an upstream system adds a column or changes a date format unexpectedly, the load fails loudly instead of guessing.