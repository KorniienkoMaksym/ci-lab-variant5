-- ПРИКЛАД сценарного файлу для варіанта 2: три доби 01–03.12.2025 з відомими «правильними відповідями».
-- Детерміновані значення (без random) — однаковий результат у всіх. Повторний запуск безпечний.
DELETE FROM airq.heat_reading
WHERE measured_at >= timestamptz '2025-12-01 00:00+02' AND measured_at < timestamptz '2025-12-04 00:00+02';

INSERT INTO airq.heat_reading (substation_id, measured_at, t_sup, t_ret, g_m3h)
SELECT s.substation_id, g.ts,
  -- температура подачі: норма 80 °C; ITP-03 03.12 — недогрів 54 °C
  CASE WHEN s.code = 'ITP-03' AND d = date '2025-12-03' THEN 54 ELSE 80 END + 3 * cos(2 * pi() * (hr - 6) / 24),
  -- зворотка: ITP-02 02.12 — тепла погода, малий перепад (6 °C)
  CASE WHEN s.code = 'ITP-02' AND d = date '2025-12-02' THEN 74
       WHEN s.code = 'ITP-03' AND d = date '2025-12-03' THEN 36 ELSE 55 END + 2 * cos(2 * pi() * (hr - 6) / 24),
  -- витрата: ITP-01 02.12 з 06:00 до 13:59 — насос зупинився
  CASE WHEN s.code = 'ITP-01' AND d = date '2025-12-02' AND hr BETWEEN 6 AND 13 THEN 0
       ELSE round(s.nominal_kw / 1.163 / 25 * 0.75, 2) END
FROM airq.heat_substation s
CROSS JOIN generate_series(timestamptz '2025-12-01 00:00+02', timestamptz '2025-12-03 23:00+02', interval '1 hour') AS g(ts)
CROSS JOIN LATERAL (SELECT (g.ts AT TIME ZONE 'Europe/Kyiv')::date AS d,
                           extract(hour FROM g.ts AT TIME ZONE 'Europe/Kyiv')::int AS hr) AS t
WHERE NOT (s.code = 'ITP-04' AND d = date '2025-12-03' AND hr >= 8);   -- ITP-04 03.12: лише 8 год даних
