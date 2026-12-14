SET client_encoding = 'UTF8';
SET search_path TO airq, public;

SELECT setseed(0.42);

BEGIN;

-- 1. Довідник зливових колекторів (6 об'єктів у 4 районах Харкова)
INSERT INTO storm_collector (code, name, district_id, depth_cm, diameter_mm, installed_on, has_backflow_valve, material)
SELECT v.code, v.name, d.district_id, v.depth_cm, v.diameter_mm, v.installed_on::date, v.has_backflow_valve, v.material
FROM (VALUES
    ('SC-01', 'Колектор просп. Героїв Харкова', 'Індустріальний',  200.0, 1200, '2018-06-15', TRUE,  'поліетилен (ПНД)'),
    ('SC-02', 'Колектор вул. Сумська',           'Київський',       250.0, 1500, '2016-09-20', TRUE,  'залізобетон'),
    ('SC-03', 'Колектор вул. Полтавський Шлях',  'Холодногірський', 180.0, 1000, '2012-04-10', FALSE, 'поліетилен (ПНД)'),
    ('SC-04', 'Колектор просп. Науки',           'Шевченківський',  240.0, 1400, '2020-08-05', TRUE,  'залізобетон'),
    ('SC-05', 'Колектор просп. Індустріальний',  'Індустріальний',  190.0, 1100, '2015-11-12', FALSE, 'поліетилен (ПНД)'),
    ('SC-06', 'Колектор вул. Академіка Павлова', 'Київський',       220.0, 1300, '2019-05-28', TRUE,  'залізобетон')
) AS v(code, name, district, depth_cm, diameter_mm, installed_on, has_backflow_valve, material)
JOIN district d ON d.name = v.district
ON CONFLICT (code) DO NOTHING;


-- 2. Погодинна сітка на 45 діб (1080 годин: 2025-10-01 .. 2025-11-14)
--    та 3 зливи різної інтенсивності в усіх районах:
--    Злива 1 (помірна):      2025-10-12 14:00 (пік 18.0 мм/год)
--    Злива 2 (сильна):       2025-10-26 08:00 (пік 34.0 мм/год)
--    Злива 3 (екстремальна): 2025-11-08 18:00 (пік 48.0 мм/год)
WITH hours AS (
    SELECT generate_series(
        '2025-10-01 00:00:00+02'::timestamptz,
        '2025-11-14 23:00:00+02'::timestamptz,
        interval '1 hour'
    ) AS ts
),
rain_profile AS (
    SELECT
        d.district_id,
        h.ts,
        CASE
            -- Злива 1 (12.10)
            WHEN h.ts = '2025-10-12 13:00:00+02' THEN  6.5
            WHEN h.ts = '2025-10-12 14:00:00+02' THEN 18.0
            WHEN h.ts = '2025-10-12 15:00:00+02' THEN  7.5
            -- Злива 2 (26.10)
            WHEN h.ts = '2025-10-26 07:00:00+02' THEN 12.0
            WHEN h.ts = '2025-10-26 08:00:00+02' THEN 34.0
            WHEN h.ts = '2025-10-26 09:00:00+02' THEN 21.0
            WHEN h.ts = '2025-10-26 10:00:00+02' THEN  5.5
            -- Злива 3 (08.11)
            WHEN h.ts = '2025-11-08 17:00:00+02' THEN 16.0
            WHEN h.ts = '2025-11-08 18:00:00+02' THEN 48.0
            WHEN h.ts = '2025-11-08 19:00:00+02' THEN 41.0
            WHEN h.ts = '2025-11-08 20:00:00+02' THEN 14.0
            ELSE 0.0
        END AS rain_mm_h
    FROM district d
    CROSS JOIN hours h
)
INSERT INTO rainfall (district_id, measured_at, rain_mm_h)
SELECT district_id, ts, rain_mm_h
FROM rain_profile
ON CONFLICT (district_id, measured_at) DO NOTHING;

-- 3. Відгук рівня води в 6 колекторах (6 * 1080 = 6480 рядків) із запізненням 1-3 год:
--    SC-01, SC-04: запізнення 1 год (швидкий водозбір)
--    SC-02, SC-06: запізнення 2 год (середній водозбір)
--    SC-03, SC-05: запізнення 3 год (повільний водозбір)
WITH collector_params AS (
    SELECT
        collector_id,
        code,
        district_id,
        depth_cm,
        CASE
            WHEN code IN ('SC-01', 'SC-04') THEN interval '1 hour'
            WHEN code IN ('SC-02', 'SC-06') THEN interval '2 hours'
            ELSE interval '3 hours'
        END AS lag_interval,
        CASE code
            WHEN 'SC-01' THEN 24.0
            WHEN 'SC-02' THEN 30.0
            WHEN 'SC-03' THEN 22.0
            WHEN 'SC-04' THEN 28.0
            WHEN 'SC-05' THEN 23.0
            WHEN 'SC-06' THEN 26.0
        END AS base_level,
        CASE code
            WHEN 'SC-01' THEN 3.25
            WHEN 'SC-02' THEN 3.85
            WHEN 'SC-03' THEN 3.05
            WHEN 'SC-04' THEN 3.60
            WHEN 'SC-05' THEN 3.22
            WHEN 'SC-06' THEN 3.45
        END AS response_coef
    FROM storm_collector
)
INSERT INTO level_reading (collector_id, measured_at, level_cm)
SELECT
    cp.collector_id,
    r_now.measured_at,
    LEAST(
        cp.depth_cm,
        round((
            cp.base_level
            + 2.5 * cos(2 * pi() * (extract(hour FROM r_now.measured_at) - 18) / 24.0)
            + random() * 2.0
            + cp.response_coef * COALESCE(r_lag.rain_mm_h, 0)
        )::numeric, 1)
    ) AS level_cm
FROM collector_params cp
JOIN rainfall r_now
    ON r_now.district_id = cp.district_id
LEFT JOIN rainfall r_lag
    ON r_lag.district_id = cp.district_id
   AND r_lag.measured_at = r_now.measured_at - cp.lag_interval
ON CONFLICT (collector_id, measured_at) DO NOTHING;

COMMIT;
ANALYZE storm_collector;
ANALYZE rainfall;
ANALYZE level_reading;
