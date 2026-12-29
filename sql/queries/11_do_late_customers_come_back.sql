-- 11. Does a late delivery cost us the next order?
-- Techniques: LEAD over a customer's order history, censoring of incomplete follow-up
-- Customer IDs restart in October 2017 (query 01), so nobody can be seen coming back after
-- September. Each order needs a full 180 days of follow-up before that point, otherwise
-- customers who had no chance to return would be counted as lost.
WITH params AS (
    SELECT DATE '2017-09-30' AS last_usable_day, 180 AS follow_up_days
),
history AS (
    SELECT o.customer_id, o.order_date, o.is_late, o.is_cancelled,
           lead(o.order_date) OVER (PARTITION BY o.customer_id
                                    ORDER BY o.order_ts, o.order_id) AS next_order_date
    FROM analytics.orders o
    CROSS JOIN params p
    WHERE o.order_date <= p.last_usable_day
)
SELECT CASE WHEN is_late THEN 'After a late order' ELSE 'After an on-time order' END AS situation,
       count(*)                                                                   AS orders,
       count(*) FILTER (WHERE next_order_date <= order_date + p.follow_up_days)   AS came_back_180d,
       round(100.0 * count(*) FILTER (WHERE next_order_date <= order_date + p.follow_up_days)
             / count(*), 1)                                                       AS came_back_pct
FROM history
CROSS JOIN params p
WHERE NOT is_cancelled
  AND order_date <= p.last_usable_day - p.follow_up_days
GROUP BY is_late
ORDER BY is_late DESC;
