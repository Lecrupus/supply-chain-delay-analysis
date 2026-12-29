-- 04. Which shipping modes run late, and which contribute most of the late orders?
-- Techniques: CTE, window SUM for shares, RANK
WITH by_mode AS (
    SELECT shipping_mode,
           min(days_promised)              AS promised_days,
           count(*)                        AS shipped_orders,
           count(*) FILTER (WHERE is_late) AS late_orders
    FROM analytics.shipped_orders
    GROUP BY shipping_mode
)
SELECT shipping_mode, promised_days, shipped_orders, late_orders,
       round(100.0 * late_orders / shipped_orders, 1)              AS late_pct,
       round(100.0 * shipped_orders / sum(shipped_orders) OVER (), 1) AS pct_of_shipped,
       round(100.0 * late_orders / sum(late_orders) OVER (), 1)    AS pct_of_all_late,
       rank() OVER (ORDER BY late_orders::numeric / shipped_orders DESC) AS worst_rank
FROM by_mode
ORDER BY worst_rank;
