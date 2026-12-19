SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- v03. Пояснення найважливішого висновку (замініть добу, об'єкт і дію)
SELECT * FROM kb.explain('my', date '2025-12-02', '…', '…');
