SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- k06. Тести бази знань на еталонних випадках і перевірка цілісності правил
SELECT * FROM kb.run_tests('air');

SELECT count(*) AS checks, count(*) FILTER (WHERE passed) AS passed
FROM kb.run_tests('air');

SELECT * FROM kb.check_rules('air');
