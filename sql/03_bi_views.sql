-- 03_bi_views.sql
-- The star schema Power BI reads. Views, so the dashboard always matches the SQL.

DROP SCHEMA IF EXISTS bi CASCADE;
CREATE SCHEMA bi;

CREATE VIEW bi.fact_orders AS
SELECT order_id, customer_id, order_date, shipping_mode, order_region,
       customer_segment, payment_type, days_promised, days_actual, days_vs_promise,
       extract(hour FROM order_ts)::int AS order_hour,
       is_cancelled::int AS is_cancelled,
       is_late::int      AS is_late,
       net_sales, profit
FROM analytics.orders;

CREATE VIEW bi.dim_date AS
SELECT d::date                              AS date,
       extract(year FROM d)::int            AS year,
       date_trunc('month', d)::date         AS month_start,
       to_char(d, 'Mon YYYY')               AS month_label
FROM generate_series(
        (SELECT date_trunc('year', min(order_date)) FROM analytics.orders),
        (SELECT date_trunc('year', max(order_date)) + interval '1 year - 1 day' FROM analytics.orders),
        interval '1 day') AS d;

CREATE VIEW bi.dim_shipping_mode AS
SELECT shipping_mode, min(days_promised) AS promised_days,
       row_number() OVER (ORDER BY min(days_promised))::int AS sort_order
FROM analytics.orders
GROUP BY shipping_mode;

CREATE VIEW bi.dim_region AS
SELECT order_region, min(market) AS market
FROM analytics.orders
GROUP BY order_region;

-- One row per value of each candidate driver, in long format, for the
-- "what does not explain lateness" visual. Same logic as queries/09.
CREATE VIEW bi.late_rate_by_factor AS
WITH long_form AS (
    SELECT f.factor, f.value, o.order_id, o.is_late
    FROM analytics.shipped_orders o
    CROSS JOIN LATERAL (VALUES
        ('Shipping mode',    o.shipping_mode),
        ('Region',           o.order_region),
        ('Customer segment', o.customer_segment),
        ('Payment type',     o.payment_type),
        ('Order weekday',    to_char(o.order_date, 'FMDay'))
    ) AS f(factor, value)
    UNION ALL
    SELECT DISTINCT 'Product department', i.department_name, o.order_id, o.is_late
    FROM analytics.shipped_orders o
    JOIN analytics.order_items i USING (order_id)
)
SELECT factor, value, count(*) AS orders, avg(is_late::int)::numeric(10,8) AS late_rate
FROM long_form
GROUP BY factor, value;

-- Replays every shipped order against corrected promises, one change at a time (cumulative).
-- days_actual is never touched: these scenarios change what we say, not how fast we ship.
CREATE VIEW bi.promise_scenarios AS
WITH steps (step, change) AS (
    VALUES (0, 'Today'),
           (1, 'First Class promises 2 days'),
           (2, 'Second Class sold as Standard'),
           (3, 'Same Day closes at noon'),
           (4, 'Optional: Standard promises 5 days')
),
replayed AS (
    SELECT s.step, s.change, o.days_actual, o.days_promised,
           CASE
               WHEN o.shipping_mode = 'First Class'    AND s.step >= 1 THEN 2
               WHEN o.shipping_mode = 'Second Class'   AND s.step >= 4 THEN 5
               WHEN o.shipping_mode = 'Second Class'   AND s.step >= 2 THEN 4
               WHEN o.shipping_mode = 'Same Day'       AND s.step >= 3
                    AND o.order_ts::time >= TIME '12:00'               THEN 1  -- sold as next day
               WHEN o.shipping_mode = 'Standard Class' AND s.step >= 4 THEN 5
               ELSE o.days_promised
           END AS new_promise
    FROM analytics.shipped_orders o
    CROSS JOIN steps s
)
SELECT step, change,
       count(*)                                             AS shipped_orders,
       count(*) FILTER (WHERE days_actual > new_promise)    AS late_orders,
       count(*) FILTER (WHERE new_promise > days_promised)  AS orders_promised_longer,
       avg(days_actual)::numeric(10,4)                      AS avg_days_taken
FROM replayed
GROUP BY step, change;
