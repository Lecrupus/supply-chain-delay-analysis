-- 05. Is transport slow, or is the promise wrong?
-- Techniques: CTE, window share within partition, running total
-- Shows how many days each mode really takes, next to the days it promises.
WITH days AS (
    SELECT shipping_mode, days_promised, days_actual, count(*) AS orders
    FROM analytics.shipped_orders
    GROUP BY shipping_mode, days_promised, days_actual
)
SELECT shipping_mode, days_promised, days_actual, orders,
       round(100.0 * orders / sum(orders) OVER w, 1)                         AS pct_of_mode,
       round(100.0 * sum(orders) OVER (w ORDER BY days_actual)
             / sum(orders) OVER w, 1)                                        AS cumulative_pct,
       round(sum(orders * days_actual) OVER w / sum(orders) OVER w, 2)       AS mode_avg_actual_days,
       days_actual > days_promised                                           AS counts_as_late
FROM days
WINDOW w AS (PARTITION BY shipping_mode)
ORDER BY days_promised, days_actual;
