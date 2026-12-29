-- 10. Is Second Class a different service from Standard Class?
-- Techniques: conditional aggregation as a pivot, running totals, margin of error
-- Second Class promises 2 days and Standard 4. If the service were faster, more Second Class
-- orders would arrive in the early days. The last row compares the averages.
WITH days AS (
    SELECT days_actual,
           count(*) FILTER (WHERE shipping_mode = 'Second Class')   AS second_class,
           count(*) FILTER (WHERE shipping_mode = 'Standard Class') AS standard_class
    FROM analytics.shipped_orders
    WHERE shipping_mode IN ('Second Class', 'Standard Class')
    GROUP BY days_actual
),
by_day AS (
    SELECT days_actual,
           100.0 * second_class   / sum(second_class)   OVER ()                              AS second_pct,
           100.0 * standard_class / sum(standard_class) OVER ()                              AS standard_pct,
           100.0 * sum(second_class)   OVER (ORDER BY days_actual) / sum(second_class)   OVER () AS second_cum,
           100.0 * sum(standard_class) OVER (ORDER BY days_actual) / sum(standard_class) OVER () AS standard_cum
    FROM days
),
averages AS (
    SELECT avg(days_actual) FILTER (WHERE shipping_mode = 'Second Class')   AS second_avg,
           avg(days_actual) FILTER (WHERE shipping_mode = 'Standard Class') AS standard_avg,
           1.96 * sqrt(var_samp(days_actual) FILTER (WHERE shipping_mode = 'Second Class')
                       / count(*) FILTER (WHERE shipping_mode = 'Second Class')
                     + var_samp(days_actual) FILTER (WHERE shipping_mode = 'Standard Class')
                       / count(*) FILTER (WHERE shipping_mode = 'Standard Class'))           AS margin
    FROM analytics.shipped_orders
)
SELECT measure, second_class, standard_class, difference,
       second_cumulative, standard_cumulative, margin_of_error
FROM (
    SELECT days_actual                                  AS sort,
           'Shipped in ' || days_actual || ' days, %'   AS measure,
           round(second_pct, 1)                         AS second_class,
           round(standard_pct, 1)                       AS standard_class,
           round(second_pct - standard_pct, 1)          AS difference,
           round(second_cum, 1)                         AS second_cumulative,
           round(standard_cum, 1)                       AS standard_cumulative,
           NULL::numeric                                AS margin_of_error
    FROM by_day
    UNION ALL
    SELECT 99, 'Average days', round(second_avg, 3), round(standard_avg, 3),
           round(second_avg - standard_avg, 3), NULL, NULL, round(margin::numeric, 3)
    FROM averages
) AS report
ORDER BY sort;
