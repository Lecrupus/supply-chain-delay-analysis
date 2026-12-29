-- 12. How much of the late rate is a wrong promise?
-- Techniques: scenario replay (view bi.promise_scenarios), LAG, FIRST_VALUE
-- Changes are cumulative and leave transport exactly as it was: avg_days_taken never moves.
-- This fixes the promise, not the speed. Customers wait just as long, and longer promises may
-- reduce sales, which this data cannot measure.
WITH scenarios AS (
    SELECT step, change, late_orders, orders_promised_longer, avg_days_taken,
           100.0 * late_orders / shipped_orders AS late_pct
    FROM bi.promise_scenarios
)
SELECT step, change, late_orders,
       round(late_pct, 1)                                               AS late_pct,
       round(late_pct - lag(late_pct) OVER (ORDER BY step), 1)          AS change_pts,
       round(late_pct - first_value(late_pct) OVER (ORDER BY step), 1)  AS change_since_today_pts,
       orders_promised_longer,
       round(avg_days_taken, 2)                                         AS avg_days_taken
FROM scenarios
ORDER BY step;
