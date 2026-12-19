SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- v01. Факти вашого домену за сценарні доби (замініть 'my' і дати)
SELECT day, obj, attr, value FROM kb.v_facts_my
WHERE day BETWEEN date '2025-12-01' AND date '2025-12-03'
ORDER BY day, obj, attr;
