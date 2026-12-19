SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- k07. База знань на даних ПР7 за весь 2025 рік: скільки діб кожна станція потребувала б дії
SELECT * FROM kb.infer('air', date '2025-01-01', date '2025-12-31');

SELECT f.obj,
       count(*) FILTER (WHERE f.attr = 'public_alert')       AS alert_days,
       count(*) FILTER (WHERE f.attr = 'inspection_request') AS inspection_days,
       count(*) FILTER (WHERE f.attr = 'maintenance_ticket') AS ticket_days,
       count(*) FILTER (WHERE f.attr = 'pm25_exceed')        AS exceed_days
FROM kb.fact f
WHERE f.domain = 'air' AND f.derived
GROUP BY f.obj ORDER BY f.obj;

-- місяці з найбільшою кількістю сповіщень
SELECT to_char(day, 'YYYY-MM') AS month, count(*) AS alert_station_days
FROM kb.fact WHERE domain = 'air' AND attr = 'public_alert'
GROUP BY 1 ORDER BY 2 DESC, 1 LIMIT 5;
