-- V9__kb_variant.sql — база знань ВАШОГО варіанта. Скопіюйте в pr8/db/migration/ і перейменуйте, напр. V9__kb_heat.sql,
-- і змініть назву в pr8/db/migrate_kb.sql (у трьох місцях блоку V9).
-- Зразок повністю заповненого файлу — pr8/examples/V9__kb_heat_example.sql (варіант 2).
-- Замініть 'my' на короткий код домену (латиницею): heat, light, storm, waste, noise, energy, shelter, water, parking, room.

-- 1. ФАКТИ: подання з колонками (day date, obj text, attr text, value numeric).
--    Один об'єкт діагностики (obj) — ваш ІТП, контейнер, лінія… (його код, а не id).
--    Одна строка — одна ознака за добу. Повноту даних (completeness) обчислюйте через календар
--    (усі доби × усі об'єкти) і LEFT JOIN — інакше доба без даних «зникне» разом з проблемою.
CREATE VIEW kb.v_facts_my AS
WITH h AS (
  SELECT o.code AS obj, r.measured_at, (r.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day, r.value  -- TODO
  FROM airq.my_reading r JOIN airq.my_object o ON o.object_id = r.object_id                               -- TODO
),
cal AS (
  SELECT o.code AS obj, d::date AS day
  FROM airq.my_object o,                                                                                   -- TODO
       generate_series((SELECT min(day) FROM h), (SELECT max(day) FROM h), interval '1 day') d
),
daily AS (
  SELECT c.obj, c.day,
         avg(h.value)                AS value_avg,       -- TODO: ваші ознаки (5–8)
         count(h.measured_at) / 24.0 AS completeness
  FROM cal c LEFT JOIN h ON h.obj = c.obj AND h.day = c.day
  GROUP BY c.obj, c.day
)
SELECT d.day, d.obj, v.attr, round(v.value::numeric, 3) AS value
FROM daily d
CROSS JOIN LATERAL (VALUES
  ('value_avg', d.value_avg),                                                                              -- TODO
  ('completeness', d.completeness)) AS v(attr, value);

INSERT INTO kb.domain VALUES ('my', 'Діагностика … (варіант №)', 'kb.v_facts_my');                         -- TODO

-- 2. СЛОВНИК ПОНЯТЬ: кожна ознака подання (measured), кожен проміжний висновок (derived), кожна дія (action)
INSERT INTO kb.attribute (domain, attr, kind, unit, description) VALUES
 ('my','value_avg',    'measured','…',     '…'),                                                           -- TODO
 ('my','completeness', 'measured','частка','Частка годин доби з вимірами'),
 ('my','data_ok',      'derived', NULL,    'Дані доби повні'),
 ('my','data_gap',     'derived', NULL,    'Пропуск даних');

-- 3. ПРАВИЛА: 8–12; щонайменше 2 ланцюжки з проміжними висновками; щонайменше 2 різні дії;
--    кожне правило — з поясненням і джерелом знання
INSERT INTO kb.rule (rule_id, domain, conclusion, cf, priority, explanation, source) VALUES
 ('M01','my','data_ok',  1.00, 10, 'Є щонайменше 75 % погодинних вимірів', 'Регламент …'),
 ('M02','my','data_gap', 1.00, 10, 'Менше 75 % погодинних вимірів',        'Регламент …');
INSERT INTO kb.rule_condition (rule_id, attr, op, value) VALUES
 ('M01','completeness','>=',0.75),
 ('M02','completeness','<',0.75);

-- 4. ЕТАЛОННІ ВИПАДКИ: щонайменше 4 (норма + 3 різні ситуації), разом щонайменше 10 очікувань,
--    серед них і «повинно бути», і «не повинно бути»
INSERT INTO kb.test_case VALUES ('M-T1','my','Норма');                                                     -- TODO
INSERT INTO kb.test_fact (case_id, attr, value) VALUES ('M-T1','completeness',1);                          -- TODO
INSERT INTO kb.test_expect (case_id, conclusion, expected, min_cf) VALUES ('M-T1','data_gap',false,0);     -- TODO
