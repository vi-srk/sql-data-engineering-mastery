\# Week 4: Recursive CTEs — Graph Traversal \& Hierarchical Lineage



\## Why This Matters in Data Engineering

Real data pipelines are rarely flat tables—they are \*\*directed graphs\*\* (like table-to-table data lineage) or \*\*hierarchies\*\* (like org charts, product categories, or nested bills of materials). A standard `JOIN` only traverses a fixed number of relationships unless you write multiple joins by hand, and you still wouldn't know depth in advance.



A \*\*recursive CTE\*\* (`WITH RECURSIVE`) solves variable-depth traversal in SQL by repeatedly joining a query back to its own previous results until no new rows are produced.



\---



\## How the Code Works (`week4\_lab.sql`)



\### 1. Modeling Lineage Edges (`DROP TABLE IF EXISTS`, `CREATE TABLE` \& `INSERT OR IGNORE`)

```sql

DROP TABLE IF EXISTS table\_lineage;



CREATE TABLE table\_lineage (

&#x20;   downstream\_table VARCHAR NOT NULL,

&#x20;   upstream\_table VARCHAR NOT NULL,

&#x20;   PRIMARY KEY (downstream\_table, upstream\_table)

);

```

\- Each row represents one dependency edge: `upstream\_table` feeds `downstream\_table`.

\- A composite primary key `(downstream\_table, upstream\_table)` blocks exact duplicate edges while allowing a downstream table (such as `fct\_customer\_revenue`) to depend on multiple upstream tables.

\- Because primary key columns cannot be `NULL`, `'ROOT'` is used to identify top-level source tables (`raw\_customers`, `raw\_orders`).

\- `DROP TABLE IF EXISTS` + `CREATE TABLE` keeps re-runs clean even if the schema changes, and `INSERT OR IGNORE` prevents primary key errors on duplicate seed rows.



\### 2. The Anchor Member (Iteration 0)

```sql

SELECT

&#x20;   downstream\_table AS table\_name,

&#x20;   upstream\_table,

&#x20;   0 AS hop\_level,

&#x20;   downstream\_table AS lineage\_path

FROM table\_lineage

WHERE upstream\_table = 'ROOT'

```

\- Runs first to establish the starting nodes (`hop\_level = 0`).

\- Sets `lineage\_path` to the root table name so subsequent steps can build a readable trail.



\### 3. The Recursive Member (`UNION ALL` + Self-Reference)

```sql

UNION ALL



SELECT

&#x20;   tl.downstream\_table AS table\_name,

&#x20;   tl.upstream\_table,

&#x20;   lt.hop\_level + 1 AS hop\_level,

&#x20;   lt.lineage\_path || ' -> ' || tl.downstream\_table AS lineage\_path

FROM table\_lineage tl

JOIN lineage\_tree lt

&#x20;   ON tl.upstream\_table = lt.table\_name

```

\- `UNION ALL` combines the anchor rows and each newly discovered hop without discarding duplicate paths.

\- `JOIN lineage\_tree lt ON tl.upstream\_table = lt.table\_name` matches newly discovered tables in the current step against tables found in the immediately preceding step.

\- `lt.hop\_level + 1` tracks how many transformations deep each table is from its source.

\- `lt.lineage\_path || ' -> ' || tl.downstream\_table` builds the full path string from source to downstream table using `||` concatenation.



\### 4. Reading Multiple Paths (`fct\_customer\_revenue` \& `rpt\_exec\_kpis`)

\- `fct\_customer\_revenue` receives data from both `stg\_customers` (hop 2) and `int\_order\_items` (hop 3).

\- Because `rpt\_exec\_kpis` depends on `fct\_customer\_revenue`, it appears along both lineage paths (at hop 3 and hop 4).

\- Preserving every path is valuable during incident debugging and impact analysis when you need to trace every route from a source table to a downstream dashboard or report.



\---



\## How to Run in DuckDB (Windows Command Prompt)



1\. Open Command Prompt in `week4\_recursive\_ctes`:

&#x20;  ```cmd

&#x20;  cd C:\\Projects\\sql-data-engineering-mastery\\week4\_recursive\_ctes

&#x20;  ```

2\. Start DuckDB with the Week 4 database file:

&#x20;  ```cmd

&#x20;  ..\\duckdb.exe week4\_practice.duckdb

&#x20;  ```

3\. Run the lab script:

&#x20;  ```sql

&#x20;  .read week4\_lab.sql

&#x20;  ```

4\. Exit DuckDB when finished so the database file lock is released:

&#x20;  ```sql

&#x20;  .exit

&#x20;  ```



\---



\## Pushing to GitHub

From `C:\\Projects\\sql-data-engineering-mastery`:

```cmd

git status

git add week4\_recursive\_ctes/week4\_lab.sql week4\_recursive\_ctes/README.md

git commit -m "feat(week4): add recursive CTE lineage lab and detailed README"

git push origin main

```

