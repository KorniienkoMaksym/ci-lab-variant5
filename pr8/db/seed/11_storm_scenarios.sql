-- 11_storm_scenarios.sql — 3 сценарні доби для варіанта 3 (10–12.11.2025)
-- SC-01 (10.11): злива + швидке зростання рівня > 80% -> warn_traffic
-- SC-02 (11.11): повільний спад після зливи (засмічення) -> dispatch_cleaning
-- SC-03 (12.11): різкий стрибок без опадів -> maintenance
-- SC-04 (12.11): обрив зв'язку (лише 8 год даних) -> maintenance

DELETE FROM airq.level_reading
WHERE measured_at >= timestamptz '2025-11-10 00:00+02'
  AND measured_at <  timestamptz '2025-11-13 00:00+02';

DELETE FROM airq.rainfall
WHERE measured_at >= timestamptz '2025-11-10 00:00+02'
  AND measured_at <  timestamptz '2025-11-13 00:00+02';

INSERT INTO airq.rainfall (district_id, measured_at, rain_mm_h)
SELECT d.district_id, g.ts,
       CASE
         WHEN (g.ts AT TIME ZONE 'Europe/Kyiv')::date = date '2025-11-10'
              AND extract(hour FROM g.ts AT TIME ZONE 'Europe/Kyiv') BETWEEN 10 AND 12 THEN 12.0
         WHEN (g.ts AT TIME ZONE 'Europe/Kyiv')::date = date '2025-11-11'
              AND extract(hour FROM g.ts AT TIME ZONE 'Europe/Kyiv') BETWEEN 8 AND 10 THEN 9.0
         ELSE 0.0
       END
FROM airq.district d
CROSS JOIN generate_series(
    timestamptz '2025-11-10 00:00+02',
    timestamptz '2025-11-12 23:00+02',
    interval '1 hour'
) AS g(ts);

INSERT INTO airq.level_reading (collector_id, measured_at, level_cm)
SELECT sc.collector_id, g.ts,
       round((
         CASE
           -- SC-01 10.11: критична злива (>80% глибини)
           WHEN sc.code = 'SC-01' AND t.d = date '2025-11-10' AND t.hr = 11 THEN sc.depth_cm * 0.65
           WHEN sc.code = 'SC-01' AND t.d = date '2025-11-10' AND t.hr BETWEEN 12 AND 13 THEN sc.depth_cm * 0.90
           -- SC-02 11.11: засмічення (увечері рівень тримається >= 60%)
           WHEN sc.code = 'SC-02' AND t.d = date '2025-11-11' AND t.hr BETWEEN 12 AND 23 THEN sc.depth_cm * 0.64
           -- SC-03 12.11: різкий стрибок без дощу (+35 см/год)
           WHEN sc.code = 'SC-03' AND t.d = date '2025-11-12' AND t.hr = 14 THEN sc.depth_cm * 0.20 + 40
           ELSE sc.depth_cm * 0.20 + 2 * sin(t.hr / 3.0)
         END
       )::numeric, 1)
FROM airq.storm_collector sc
CROSS JOIN generate_series(
    timestamptz '2025-11-10 00:00+02',
    timestamptz '2025-11-12 23:00+02',
    interval '1 hour'
) AS g(ts)
CROSS JOIN LATERAL (
    SELECT (g.ts AT TIME ZONE 'Europe/Kyiv')::date AS d,
           extract(hour FROM g.ts AT TIME ZONE 'Europe/Kyiv')::int AS hr
) AS t
WHERE NOT (sc.code = 'SC-04' AND t.d = date '2025-11-12' AND t.hr >= 8);
