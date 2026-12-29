-- 07. Are some regions worse than others, and is it really the region?
-- Techniques: chained CTEs, DENSE_RANK, expected-vs-actual (mix adjustment), margin of error
-- "Expected" is the late rate a region would have if every order ran at the company-wide rate
-- for its shipping mode. What is left over is the region's own effect.
WITH mode_rate AS (
    SELECT shipping_mode, avg(is_late::int) AS late_rate
    FROM analytics.shipped_orders
    GROUP BY shipping_mode
),
regions AS (
    SELECT o.market, o.order_region,
           count(*)            AS shipped_orders,
           avg(o.is_late::int) AS actual_rate,
           avg(m.late_rate)    AS expected_rate
    FROM analytics.shipped_orders o
    JOIN mode_rate m USING (shipping_mode)
    GROUP BY o.market, o.order_region
)
SELECT dense_rank() OVER (ORDER BY actual_rate DESC)   AS worst_rank,
       market, order_region, shipped_orders,
       round(100 * actual_rate, 1)                     AS late_pct,
       round(100 * expected_rate, 1)                   AS expected_late_pct,
       round(100 * (actual_rate - expected_rate), 1)   AS region_effect_pts,
       round((196 * sqrt(actual_rate * (1 - actual_rate) / shipped_orders))::numeric, 1) AS margin_of_error_pts
FROM regions
ORDER BY worst_rank, order_region;
