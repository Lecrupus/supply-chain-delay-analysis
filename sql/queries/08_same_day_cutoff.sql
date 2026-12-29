-- 08. Why does Same Day miss its promise half the time?
-- Techniques: CTE, window share, first and last order time in each group
-- Every Same Day order ships 12 hours after it is placed, so anything ordered from noon
-- onwards ships the next day.
WITH same_day AS (
    SELECT o.order_id, o.order_ts::time AS ordered_at, o.is_late,
           i.ship_ts - o.order_ts       AS time_to_ship
    FROM analytics.shipped_orders o
    JOIN LATERAL (SELECT max(ship_ts) AS ship_ts
                  FROM analytics.order_items WHERE order_id = o.order_id) i ON true
    WHERE o.shipping_mode = 'Same Day'
)
SELECT CASE WHEN ordered_at < TIME '12:00' THEN 'Before noon' ELSE 'Noon or later' END AS ordered,
       count(*)                                              AS shipped_orders,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1)    AS pct_of_orders,
       count(*) FILTER (WHERE is_late)                       AS late_orders,
       round(100.0 * avg(is_late::int), 1)                   AS late_pct,
       min(ordered_at)                                       AS first_order,
       max(ordered_at)                                       AS last_order,
       min(time_to_ship)                                     AS shortest_time_to_ship,
       max(time_to_ship)                                     AS longest_time_to_ship
FROM same_day
GROUP BY 1
ORDER BY 1;
