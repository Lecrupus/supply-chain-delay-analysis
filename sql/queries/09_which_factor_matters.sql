-- 09. Of everything we could blame, what actually explains lateness?
-- Techniques: LATERAL unpivot (in bi.late_rate_by_factor), window functions, variance explained
-- pct_explained: share of the variation in late / not late that the factor accounts for.
-- 0 means knowing the factor tells you nothing; 100 means it tells you everything.
WITH factor_values AS (
    SELECT factor, value, orders, late_rate,
           sum(orders * late_rate) OVER f / sum(orders) OVER f        AS factor_avg,
           first_value(value) OVER (f ORDER BY late_rate DESC)        AS worst_value,
           first_value(value) OVER (f ORDER BY late_rate)             AS best_value
    FROM bi.late_rate_by_factor
    WINDOW f AS (PARTITION BY factor)
)
SELECT factor,
       count(*)                                            AS groups,
       max(worst_value)                                    AS worst_group,
       round(100 * max(late_rate), 1)                      AS worst_late_pct,
       max(best_value)                                     AS best_group,
       round(100 * min(late_rate), 1)                      AS best_late_pct,
       round(100 * (max(late_rate) - min(late_rate)), 1)   AS gap_pts,
       round(100 * sum(orders * (late_rate - factor_avg) ^ 2)
             / (sum(orders) * max(factor_avg) * (1 - max(factor_avg))), 2) AS pct_explained
FROM factor_values
GROUP BY factor
ORDER BY pct_explained DESC;
