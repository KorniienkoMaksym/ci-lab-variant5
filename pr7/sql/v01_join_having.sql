SET client_encoding = 'UTF8';
SET search_path TO airq, public;

SELECT
    d.name AS district,
    count(DISTINCT sc.collector_id) AS collectors,
    count(*) AS readings_cnt,
    round(avg(lr.level_cm)::numeric, 1) AS avg_level_cm,
    round(max(lr.level_cm / sc.depth_cm * 100.0)::numeric, 1) AS max_fill_pct
FROM level_reading lr
JOIN storm_collector sc USING (collector_id)
JOIN district d USING (district_id)
WHERE lr.measured_at >= '2025-10-01' AND lr.measured_at < '2025-11-15'
GROUP BY d.name
HAVING max(lr.level_cm) > 150
ORDER BY max_fill_pct DESC;
