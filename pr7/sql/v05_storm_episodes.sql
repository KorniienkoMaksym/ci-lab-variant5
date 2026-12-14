SET client_encoding = 'UTF8';
SET search_path TO airq, public;

-- (а) Запізнення піку наповнення колекторів відносно піку опадів по кожній зливі
WITH rain_events AS (
    SELECT
        district_id,
        measured_at AS rain_peak_at,
        rain_mm_h   AS peak_rain_mm_h,
        ROW_NUMBER() OVER (PARTITION BY district_id ORDER BY measured_at) AS storm_no
    FROM (
        SELECT
            district_id,
            measured_at,
            rain_mm_h,
            LAG(rain_mm_h, 1, 0)  OVER (PARTITION BY district_id ORDER BY measured_at) AS prev_rain,
            LEAD(rain_mm_h, 1, 0) OVER (PARTITION BY district_id ORDER BY measured_at) AS next_rain
        FROM rainfall
    ) r
    WHERE rain_mm_h > 10.0
      AND rain_mm_h >= prev_rain
      AND rain_mm_h >  next_rain
),
collector_storm_response AS (
    SELECT
        re.storm_no,
        d.name AS district,
        sc.code AS collector_code,
        sc.depth_cm,
        re.rain_peak_at,
        re.peak_rain_mm_h,
        lr.measured_at AS level_measured_at,
        lr.level_cm,
        round((lr.level_cm / sc.depth_cm * 100.0)::numeric, 1) AS fill_pct,
        ROW_NUMBER() OVER (
            PARTITION BY re.storm_no, sc.collector_id
            ORDER BY lr.level_cm DESC, lr.measured_at ASC
        ) AS rn
    FROM rain_events re
    JOIN district d         ON d.district_id = re.district_id
    JOIN storm_collector sc ON sc.district_id = re.district_id
    JOIN level_reading lr   ON lr.collector_id = sc.collector_id
                           AND lr.measured_at BETWEEN re.rain_peak_at
                                                  AND re.rain_peak_at + interval '6 hours'
)
SELECT
    storm_no,
    district,
    collector_code,
    to_char(rain_peak_at, 'YYYY-MM-DD HH24:MI') AS rain_peak,
    peak_rain_mm_h,
    to_char(level_measured_at, 'YYYY-MM-DD HH24:MI') AS level_peak,
    level_cm,
    fill_pct,
    (EXTRACT(EPOCH FROM (level_measured_at - rain_peak_at)) / 60)::int AS lag_minutes
FROM collector_storm_response
WHERE rn = 1
ORDER BY storm_no, lag_minutes ASC, collector_code;

-- (б) Епізоди «рівень вище 80% глибини» (острови і проміжки) + запис тривог
WITH flagged AS (
    SELECT
        lr.collector_id,
        sc.code AS collector_code,
        d.name  AS district,
        lr.measured_at,
        lr.level_cm,
        sc.depth_cm,
        round((lr.level_cm / sc.depth_cm * 100.0)::numeric, 1) AS fill_pct,
        lr.measured_at - row_number() OVER (
            PARTITION BY lr.collector_id ORDER BY lr.measured_at
        ) * interval '1 hour' AS grp
    FROM level_reading lr
    JOIN storm_collector sc ON sc.collector_id = lr.collector_id
    JOIN district d         ON d.district_id = sc.district_id
    WHERE lr.level_cm > 0.80 * sc.depth_cm
),
episodes AS (
    SELECT
        collector_id,
        collector_code,
        district,
        MIN(measured_at) AS started_at,
        MAX(measured_at) + interval '1 hour' AS ended_at,
        COUNT(*) AS duration_hours,
        MAX(level_cm) AS peak_level_cm,
        MAX(fill_pct) AS max_fill_pct
    FROM flagged
    GROUP BY collector_id, collector_code, district, grp
),
ins AS (
    INSERT INTO collector_alert (collector_id, started_at, ended_at, peak_level_cm, fill_pct)
    SELECT collector_id, started_at, ended_at, peak_level_cm, max_fill_pct
    FROM episodes
    ON CONFLICT (collector_id, started_at) DO UPDATE
        SET ended_at      = EXCLUDED.ended_at,
            peak_level_cm = EXCLUDED.peak_level_cm,
            fill_pct      = EXCLUDED.fill_pct
    RETURNING c_alert_id
)
SELECT
    collector_code,
    district,
    to_char(started_at, 'YYYY-MM-DD HH24:MI') AS started_at,
    to_char(ended_at,   'YYYY-MM-DD HH24:MI') AS ended_at,
    duration_hours,
    peak_level_cm,
    max_fill_pct
FROM episodes
ORDER BY started_at, collector_code;
