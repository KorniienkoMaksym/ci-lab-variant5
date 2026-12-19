SELECT * FROM kb.infer('storm', date '2025-10-01', date '2025-11-12');

SELECT f.obj,
       count(*) FILTER (WHERE f.attr = 'warn_traffic')      AS warn_days,
       count(*) FILTER (WHERE f.attr = 'dispatch_cleaning') AS cleaning_days,
       count(*) FILTER (WHERE f.attr = 'maintenance')       AS maint_days,
       count(*) FILTER (WHERE f.attr = 'overflow_risk')     AS overflow_days
FROM kb.fact f
WHERE f.domain = 'storm' AND f.derived
GROUP BY f.obj
ORDER BY f.obj;
