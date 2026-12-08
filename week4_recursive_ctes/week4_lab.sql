-- Week 4: Recursive CTEs (Graph Traversal & Hierarchical Lineage)

DROP TABLE IF EXISTS table_lineage;

CREATE TABLE table_lineage (
    downstream_table VARCHAR NOT NULL,
    upstream_table VARCHAR NOT NULL, -- 'ROOT' means source/root table with no upstream parent
    PRIMARY KEY (downstream_table, upstream_table)
);

-- Idempotent seed data representing a multi-hop data pipeline
INSERT OR IGNORE INTO table_lineage (downstream_table, upstream_table) VALUES
    ('raw_orders', 'ROOT'),
    ('raw_customers', 'ROOT'),
    ('stg_orders', 'raw_orders'),
    ('stg_customers', 'raw_customers'),
    ('int_order_items', 'stg_orders'),
    ('fct_customer_revenue', 'int_order_items'),
    ('fct_customer_revenue', 'stg_customers'),
    ('rpt_exec_kpis', 'fct_customer_revenue');

-- Trace full lineage starting from root tables (where upstream_table = 'ROOT')
WITH RECURSIVE lineage_tree AS (
    -- 1. Anchor member: root/source tables with no upstream parent
    SELECT
        downstream_table AS table_name,
        upstream_table,
        0 AS hop_level,
        downstream_table AS lineage_path
    FROM table_lineage
    WHERE upstream_table = 'ROOT'

    UNION ALL

    -- 2. Recursive member: join back to find tables fed by already-visited tables
    SELECT
        tl.downstream_table AS table_name,
        tl.upstream_table,
        lt.hop_level + 1 AS hop_level,
        lt.lineage_path || ' -> ' || tl.downstream_table AS lineage_path
    FROM table_lineage tl
    JOIN lineage_tree lt
        ON tl.upstream_table = lt.table_name
)
SELECT
    table_name,
    upstream_table,
    hop_level,
    lineage_path
FROM lineage_tree
ORDER BY
    hop_level,
    lineage_path;