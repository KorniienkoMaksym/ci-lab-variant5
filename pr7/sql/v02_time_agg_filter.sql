SET client_encoding = 'UTF8';
SET search_path TO airq, public;

SELECT
    sc.code AS collector_code,
    d.name AS district,
    count(*) AS total_hours,
    count(*) FILTER (WHERE lr.level_cm > 0.50 * sc.depth_cm) AS hours_over_50pct,
    count(*) FILTER (WHERE lr.level_cm > 0.80 * sc.depth_cm) AS hours_over_80pct,
    round(max(lr.level_cm / sc.depth_cm * 100.0)::numeric, 1) AS peak_fill_pct
FROM level_reading lr
JOIN storm_collector sc USING (collector_id)
JOIN district d USING (district_id)
GROUP BY sc.code, d.name
ORDER BY hours_over_80pct DESC, peak_fill_pct DESC;
