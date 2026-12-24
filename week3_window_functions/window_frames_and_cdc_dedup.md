# Window Frames (`ROWS` vs. `RANGE`), `QUALIFY`, & CDC Deduplication

> **Related Lab:** See [`week3_lab.sql`](./week3_lab.sql) and [`README.md`](./README.md) for the hands-on DuckDB queries behind these patterns.

---

## 1. Window Frames: `ROWS` vs. `RANGE`

When you write a window function with an `ORDER BY` inside `OVER (...)`, SQL defines a **window frame**—the exact subset of rows inside the partition that get included in the calculation for the current row.

### The Hidden Default Trap
If you write:
```sql
SUM(amount) OVER (PARTITION BY customer_id ORDER BY order_date)
```
Without specifying a frame, SQL defaults to **`RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`**.
* **`RANGE` looks at *values* (peer ties):** If a customer places **two orders on the exact same date** (`2026-02-05`), `RANGE` treats both rows as ties and adds *both* amounts together on *both* rows—causing sudden jumps instead of a true step-by-step running total.
* **`ROWS` looks at *physical row positions*:** `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` adds strictly one row at a time based on your sort order.

### Side-by-Side Comparison (`ROWS` vs. `RANGE`)

Suppose Alice places two orders on `2026-02-05` ($50.00 and $30.00):

| `order_id` | `order_date` | `amount` | `RANGE` (Default when `ORDER BY` is used) | `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` |
| :--- | :--- | :--- | :--- | :--- |
| `101` | `2026-02-01` | `100.00` | `100.00` | `100.00` |
| `102` | `2026-02-05` | `50.00` | **`180.00`** *(includes row 103!)* | **`150.00`** *(true running total)* |
| `103` | `2026-02-05` | `30.00` | **`180.00`** *(same peer total)* | **`180.00`** *(final total)* |

### Production Best Practice for Running Totals & Moving Averages
Always explicitly declare **`ROWS BETWEEN ...`** alongside a deterministic tie-breaker (`order_id`) so your running totals and rolling averages never suffer from peer-tie bugs:

```sql
SELECT
    order_id,
    customer_id,
    order_date,
    amount,
    -- True step-by-step running total
    SUM(amount) OVER (
        PARTITION BY customer_id
        ORDER BY order_date ASC, order_id ASC
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_total,
    -- 3-order rolling average (current order + 2 prior orders)
    AVG(amount) OVER (
        PARTITION BY customer_id
        ORDER BY order_date ASC, order_id ASC
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ) AS rolling_3_order_avg
FROM orders;
```

### Common Frame Boundaries Cheat Sheet

| Frame Clause | Which Rows Are Included? | Common Use Case |
| :--- | :--- | :--- |
| `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` | First row in partition up to current row | Cumulative running totals & counts |
| `ROWS BETWEEN 6 PRECEDING AND CURRENT ROW` | Current row + previous 6 rows (7 total) | 7-day / 7-event moving averages |
| `ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING` | Every single row in the entire partition | Calculating `% of customer total` (`amount / SUM(amount) OVER (...)`) |

---

## 2. Cleaner Deduplication with `QUALIFY` (DuckDB, Snowflake, BigQuery, Databricks)

In standard ANSI SQL (and PostgreSQL / SQL Server), you cannot filter a window function directly inside a `WHERE` clause because SQL evaluates `WHERE` *before* window functions run. That forces you to wrap your query in a CTE:

```sql
-- Standard ANSI SQL / PostgreSQL / SQL Server approach (requires a CTE)
WITH ranked_orders AS (
    SELECT
        order_id,
        customer_id,
        order_date,
        status,
        amount,
        ROW_NUMBER() OVER (
            PARTITION BY customer_id
            ORDER BY order_date DESC, order_id DESC
        ) AS row_num
    FROM orders
)
SELECT order_id, customer_id, order_date, status, amount
FROM ranked_orders
WHERE row_num = 1;
```

### The Modern Shortcut: `QUALIFY`
Modern analytical engines—including **DuckDB, Snowflake, BigQuery, and Databricks**—support the **`QUALIFY`** clause, which filters window function results *after* `OVER (...)` runs, eliminating the extra CTE boilerplate:

```sql
-- DuckDB / Snowflake / BigQuery / Databricks approach (no CTE needed!)
SELECT
    order_id,
    customer_id,
    order_date,
    status,
    amount
FROM orders
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY customer_id
    ORDER BY order_date DESC, order_id DESC
) = 1;
```

* **Why engineers love `QUALIFY`:** You don't even have to include `row_num` in your `SELECT` list, so you avoid carrying an extra helper column into downstream `SELECT *` models or `INSERT ... ON CONFLICT` upserts.

---

## 3. Production CDC Deduplication Pattern (Handling Deletes & Late Events)

In real-world **Change Data Capture (CDC)** pipelines (such as Debezium, Fivetran, or Kafka event logs), raw landing tables contain multiple change events per primary key (`op = 'I'` for Insert, `'U'` for Update, `'D'` for Delete).

Before merging a CDC batch into your target table, data engineers deduplicate the staging batch using three production rules:

1. **Deterministic Tie-Breaking:** Order by the source event timestamp (`updated_at DESC`) **and** a monotonically increasing sequence/LSN/offset (`cdc_sequence DESC`) in case two updates happen within the exact same millisecond.
2. **Deduplicate *Before* Filtering Deletes:** Never put `WHERE op <> 'D'` *before* `ROW_NUMBER()`! If an order was created (`'I'`) at 10:00 AM and deleted (`'D'`) at 10:05 AM, filtering out `'D'` first would resurrect the deleted `'I'` record as the winner. Rank all events first, keep `row_num = 1`, and *then* handle `'D'` rows.
3. **Prevent `ON CONFLICT` Collisions:** Databases like PostgreSQL and DuckDB throw a runtime error (`ON CONFLICT DO UPDATE command cannot affect row a second time`) if the incoming `SELECT` batch contains two rows with the same `order_id`. Deduplicating with `QUALIFY ROW_NUMBER() ... = 1` guarantees at most one candidate row per key.

### Production CDC Staging-to-Target Template (DuckDB)
```sql
WITH latest_cdc_events AS (
    SELECT
        order_id,
        customer_id,
        amount,
        op_type,        -- 'I' (Insert), 'U' (Update), 'D' (Delete)
        updated_at
    FROM stg_orders_cdc
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY order_id
        ORDER BY updated_at DESC, cdc_sequence DESC
    ) = 1
)
INSERT INTO orders (order_id, customer_id, amount)
SELECT
    order_id,
    customer_id,
    amount
FROM latest_cdc_events
WHERE op_type IN ('I', 'U')  -- Filter deletes AFTER picking the latest event!
ON CONFLICT (order_id) DO UPDATE SET
    customer_id = EXCLUDED.customer_id,
    amount = EXCLUDED.amount
WHERE orders.customer_id IS DISTINCT FROM EXCLUDED.customer_id
   OR orders.amount IS DISTINCT FROM EXCLUDED.amount;
```

---

## Key Takeaways
* **Specify `ROWS BETWEEN ...`** explicitly for running totals and rolling averages so same-timestamp ties don't distort your metrics.
* **Use `QUALIFY`** in DuckDB and cloud warehouses (Snowflake, BigQuery, Databricks) to deduplicate cleanly without extra CTEs or leftover `row_num` columns.
* **Always rank CDC events *before* filtering out `'D'` (Delete) records** so deleted rows never get resurrected from older insert events.
