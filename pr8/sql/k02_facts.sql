SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- k02. Факти тестового тижня: добові ознаки станцій 07.01.2026 (одна станція — один рядок)
SELECT obj,
       max(value) FILTER (WHERE attr = 'pm25_24h')      AS pm25,
       max(value) FILTER (WHERE attr = 'pm10_24h')      AS pm10,
       max(value) FILTER (WHERE attr = 'pm_ratio')      AS ratio,
       max(value) FILTER (WHERE attr = 'city_ratio')    AS city,
       max(value) FILTER (WHERE attr = 'pm25_std')      AS std,
       max(value) FILTER (WHERE attr = 'pm25_max_jump') AS jump,
       max(value) FILTER (WHERE attr = 'completeness')  AS compl,
       max(value) FILTER (WHERE attr = 'exceed_days_7') AS exc7
FROM kb.v_facts_air
WHERE day = date '2026-01-07'
GROUP BY obj ORDER BY obj;
