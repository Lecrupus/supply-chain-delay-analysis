-- 03. How big is the problem?
-- Techniques: CTE, FILTER aggregates, percentile
WITH shipped AS (
    SELECT * FROM analytics.shipped_orders
)
SELECT (SELECT count(*) FROM analytics.orders)                          AS all_orders,
       (SELECT count(*) FROM analytics.orders WHERE is_cancelled)       AS cancelled_orders,
       count(*)                                                         AS shipped_orders,
       count(*) FILTER (WHERE is_late)                                  AS late_orders,
       round(100.0 * avg(is_late::int), 1)                              AS late_pct,
       round(avg(days_vs_promise) FILTER (WHERE is_late), 2)            AS avg_days_late,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY days_vs_promise)
           FILTER (WHERE is_late)                                       AS median_days_late,
       max(days_vs_promise)                                             AS worst_days_late,
       round(sum(net_sales) FILTER (WHERE is_late))                     AS late_net_sales,
       round(100.0 * sum(net_sales) FILTER (WHERE is_late)
             / sum(net_sales), 1)                                       AS late_sales_pct
FROM shipped;
