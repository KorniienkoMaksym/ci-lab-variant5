SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- v04. Еталонні випадки і перевірка цілісності бази правил
SELECT * FROM kb.run_tests('my');
SELECT * FROM kb.check_rules('my');
