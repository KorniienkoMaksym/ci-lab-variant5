-- 10_air_test_week.sql — «тестовий тиждень» 01–07.01.2026 для розбору ПР8.
-- Додає погодинні виміри PM2.5 і PM10 для всіх наявних каналів станцій ST01–ST06 після даних ПР7 (2025 р.).
-- Значення детерміновані (без random), тому результат однаковий у всіх. Файл можна виконувати повторно.
-- Сценарії:
--   усі станції — 01–02.01 чисте повітря, з 03.01 зимовий смог по всьому місту (опалення, безвітря)
--   ST01 — 07.01 о 14:00 одна завада (стрибок до 120 мкг/м³)
--   ST02 — «звичайна» станція в смозі (еталон для порівняння)
--   ST03 — 07.01 локальне джерело (будівельний пил поруч)
--   ST04 — придорожня станція: вищий фон щодоби
--   ST05 — з 06.01 датчик «завис» на значенні 11,0, хоча в місті смог
--   ST06 — 07.01 лише 10 год даних (збій зв'язку)
DELETE FROM airq.measurement
WHERE measured_at >= timestamptz '2026-01-01 00:00+02' AND measured_at < timestamptz '2026-01-08 00:00+02';

INSERT INTO airq.measurement (sensor_id, pollutant_code, measured_at, value, quality)
SELECT x.sensor_id, x.pollutant_code, x.ts, round(x.v::numeric, 1)::double precision, 'O'
FROM (
  SELECT sc.sensor_id, sc.pollutant_code, st.code, g.ts,
         extract(hour FROM g.ts AT TIME ZONE 'Europe/Kyiv')::int AS hr,
         (g.ts AT TIME ZONE 'Europe/Kyiv')::date AS day,
         -- базовий рівень PM2.5 станції: фон + придорожня надбавка + смог з 03.01 + локальне джерело ST03 07.01
         (CASE st.code WHEN 'ST04' THEN 17 ELSE 9 END
          + CASE WHEN (g.ts AT TIME ZONE 'Europe/Kyiv')::date >= date '2026-01-03' THEN 21 ELSE 0 END
          + CASE WHEN st.code = 'ST03' AND (g.ts AT TIME ZONE 'Europe/Kyiv')::date = date '2026-01-07' THEN 45 ELSE 0 END) AS b25,
         -- частка PM2.5 у PM10: опалювальний смог — 0,78; будівельний пил біля ST03 — 0,45; звичайно — 0,6
         CASE WHEN st.code = 'ST03' AND (g.ts AT TIME ZONE 'Europe/Kyiv')::date = date '2026-01-07' THEN 0.45
              WHEN (g.ts AT TIME ZONE 'Europe/Kyiv')::date >= date '2026-01-03' THEN 0.78
              ELSE 0.6 END AS ratio,
         coalesce(substring(st.code FROM '[0-9]+')::int, 0) AS station_no
  FROM airq.sensor_channel sc
  JOIN airq.sensor  s  ON s.sensor_id = sc.sensor_id
  JOIN airq.station st ON st.station_id = s.station_id
  CROSS JOIN generate_series(timestamptz '2026-01-01 00:00+02', timestamptz '2026-01-07 23:00+02', interval '1 hour') AS g(ts)
  WHERE sc.pollutant_code IN ('PM2.5', 'PM10')
) AS base
CROSS JOIN LATERAL (
  SELECT base.sensor_id, base.pollutant_code, base.ts,
         CASE
           WHEN base.code = 'ST05' AND base.day >= date '2026-01-06'           -- завислий датчик
             THEN CASE base.pollutant_code WHEN 'PM2.5' THEN 11.0 ELSE 18.0 END
           WHEN base.code = 'ST01' AND base.day = date '2026-01-07' AND base.hr = 14 AND base.pollutant_code = 'PM2.5'
             THEN 120.0                                                        -- одна завада
           ELSE
             -- добовий хід (максимум о 20:00) і детерміноване «тремтіння» сигналу
             (base.b25 * (1 + 0.3 * cos(2 * pi() * (base.hr - 20) / 24)) + 1.5 * sin(base.hr * 1.7 + base.station_no))
             / CASE base.pollutant_code WHEN 'PM2.5' THEN 1 ELSE base.ratio END
         END AS v
) AS x
WHERE NOT (base.code = 'ST06' AND base.day = date '2026-01-07' AND base.hr >= 10);   -- 14 год без зв'язку

ANALYZE airq.measurement;
