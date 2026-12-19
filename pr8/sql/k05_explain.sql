SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- k05. Пояснення «ЯК»: чому 07.01.2026 рекомендовано сповістити населення біля ST02
--      і чому для ST06 сповіщення немає, хоча PM2.5 перевищує настанову
SELECT * FROM kb.explain('air', date '2026-01-07', 'ST02', 'public_alert');

SELECT f.attr, f.value, f.cf, f.derived
FROM kb.fact f
WHERE f.domain = 'air' AND f.day = date '2026-01-07' AND f.obj = 'ST06'
ORDER BY f.derived, f.attr;
