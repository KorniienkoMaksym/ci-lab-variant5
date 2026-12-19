SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- v05. База знань на всіх даних варіанта (період ПР7 + сценарні доби) і творче питання
SELECT * FROM kb.infer('my', date '2025-11-01', date '2025-12-03');

SELECT f.obj, f.attr, count(*) AS days, round(avg(f.cf), 3) AS avg_cf
FROM kb.fact f JOIN kb.attribute a ON a.domain = f.domain AND a.attr = f.attr
WHERE f.domain = 'my' AND f.derived AND a.kind IN ('derived', 'action')
GROUP BY f.obj, f.attr ORDER BY f.obj, f.attr;
