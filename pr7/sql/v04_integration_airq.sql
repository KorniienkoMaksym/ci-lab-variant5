SET client_encoding = 'UTF8';
SET search_path TO airq, public;

WITH rain_days AS (
    SELECT
        district_id,
        (measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day,
        sum(rain_mm_h) AS rain_total_mm
    FROM rainfall
    WHERE measured_at >= '2025-10-01' AND measured_at < '2025-11-15'
    GROUP BY district_id, day
),
pm25_days AS (
    SELECT
        s.district_id,
        (m.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day,
        avg(m.value) AS pm25_avg
    FROM measurement m
    JOIN sensor se USING (sensor_id)
    JOIN station s USING (station_id)
    WHERE m.pollutant_code = 'PM2.5'
      AND m.quality = '0'
      AND m.measured_at >= '2025-10-01' AND m.measured_at < '2025-11-15'
    GROUP BY s.district_id, day
)
SELECT
    d.name AS district,
    count(DISTINCT sc.collector_id) AS collectors,
    round(avg(p.pm25_avg) FILTER (WHERE r.rain_total_mm = 0)::numeric, 1) AS pm25_dry_days,
    round(avg(p.pm25_avg) FILTER (WHERE r.rain_total_mm > 0)::numeric, 1) AS pm25_rain_days,
    round(max(r.rain_total_mm)::numeric, 1) AS max_daily_rain_mm
FROM district d
JOIN storm_collector sc USING (district_id)
JOIN rain_days r USING (district_id)
JOIN pm25_days p USING (district_id, day)
GROUP BY d.name
ORDER BY max_daily_rain_mm DESC;
