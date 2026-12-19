-- 11_<варіант>_scenarios.sql — сценарні доби для перевірки вашої бази знань на ДАНИХ. Скопіюйте в pr8/db/seed/.
-- Перейменуйте файл. Вимоги: щонайменше 3 доби після ваших даних ПР7; щонайменше 4 сценарії
-- (норма + 3 ситуації з таблиці 6.3); детерміновані значення (без random) — результат однаковий у всіх;
-- спочатку DELETE того самого періоду, щоб файл можна було виконувати повторно.
-- Зразок — pr8/examples/11_heat_scenarios_example.sql.
DELETE FROM airq.my_reading                                                                                -- TODO
WHERE measured_at >= timestamptz '2025-12-01 00:00+02' AND measured_at < timestamptz '2025-12-04 00:00+02';

INSERT INTO airq.my_reading (object_id, measured_at, value)                                                -- TODO
SELECT o.object_id, g.ts,
       CASE WHEN o.code = '…' AND d = date '2025-12-02' THEN 0      -- сценарій 1: …
            ELSE 50 + 10 * cos(2 * pi() * (hr - 18) / 24) END        -- норма: добовий хід
FROM airq.my_object o
CROSS JOIN generate_series(timestamptz '2025-12-01 00:00+02', timestamptz '2025-12-03 23:00+02', interval '1 hour') AS g(ts)
CROSS JOIN LATERAL (SELECT (g.ts AT TIME ZONE 'Europe/Kyiv')::date AS d,
                           extract(hour FROM g.ts AT TIME ZONE 'Europe/Kyiv')::int AS hr) AS t;
