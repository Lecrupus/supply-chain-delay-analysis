-- 06. Is it getting better or worse?
-- Techniques: CTE, LAG, rolling average with a window frame
WITH monthly AS (
    SELECT date_trunc('month', order_date)::date AS month,
           count(*)                              AS shipped_orders,
           avg(is_late::int)                     AS late_rate
    FROM analytics.shipped_orders
    GROUP BY 1
)
SELECT month, shipped_orders,
       round(100 * late_rate, 1)                                               AS late_pct,
       round(100 * (late_rate - lag(late_rate) OVER (ORDER BY month)), 1)      AS change_vs_prev_month_pts,
       round(100 * avg(late_rate) OVER (ORDER BY month
             ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 1)                     AS rolling_3m_late_pct,
       round(100 * (late_rate - lag(late_rate, 12) OVER (ORDER BY month)), 1)  AS change_vs_last_year_pts
FROM monthly
ORDER BY month;
