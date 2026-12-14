SET client_encoding = 'UTF8';
SET search_path TO airq, public;

WITH hourly_rise AS (
    SELECT
        sc.code AS collector_code,
        d.name AS district,
        lr.measured_at AT TIME ZONE 'Europe/Kyiv' AS local_time,
        lr.level_cm,
        round((lr.level_cm - lag(lr.level_cm) OVER (
            PARTITION BY lr.collector_id ORDER BY lr.measured_at
        ))::numeric, 1) AS rise_cm_h,
        round((lr.level_cm / sc.depth_cm * 100.0)::numeric, 1) AS fill_pct
    FROM level_reading lr
    JOIN storm_collector sc USING (collector_id)
    JOIN district d USING (district_id)
)
SELECT
    collector_code,
    district,
    local_time,
    level_cm,
    rise_cm_h,
    fill_pct,
    rank() OVER (ORDER BY rise_cm_h DESC NULLS LAST) AS rise_rank
FROM hourly_rise
WHERE rise_cm_h IS NOT NULL AND rise_cm_h > 40
ORDER BY rise_rank, collector_code;
