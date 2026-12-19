-- ПРИКЛАД власної частини для варіанта 2 «Теплові пункти» (V9).
-- Назви таблиць і стовпців — як у прикладі V5 з ПР7: heat_substation (code, nominal_kw), heat_reading
-- (substation_id, measured_at, t_sup, t_ret, g_m3h, q_kw). У вашій базі вони можуть відрізнятися — адаптуйте.

-- 1. Факти: добові ознаки кожного ІТП
CREATE VIEW kb.v_facts_heat AS
WITH h AS (
  SELECT s.code AS obj, s.nominal_kw, r.measured_at, (r.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day,
         r.t_sup, r.t_ret, r.g_m3h, r.q_kw
  FROM airq.heat_reading r JOIN airq.heat_substation s ON s.substation_id = r.substation_id),
cal AS (
  SELECT s.code AS obj, s.nominal_kw, d::date AS day
  FROM airq.heat_substation s,
       generate_series((SELECT min(day) FROM h), (SELECT max(day) FROM h), interval '1 day') d),
daily AS (
  SELECT c.obj, c.day,
         avg(h.q_kw) / c.nominal_kw                    AS q_load,          -- частка номінальної потужності
         avg(h.t_sup)                                  AS t_sup_avg,
         avg(h.t_sup - h.t_ret)                        AS dt_avg,
         count(*) FILTER (WHERE h.g_m3h < 0.5)         AS g_zero_hours,    -- годин без циркуляції
         count(h.measured_at) / 24.0                   AS completeness
  FROM cal c LEFT JOIN h ON h.obj = c.obj AND h.day = c.day
  GROUP BY c.obj, c.day, c.nominal_kw)
SELECT d.day, d.obj, v.attr, round(v.value::numeric, 3) AS value
FROM daily d
CROSS JOIN LATERAL (VALUES ('q_load', d.q_load), ('t_sup_avg', d.t_sup_avg), ('dt_avg', d.dt_avg),
                           ('g_zero_hours', d.g_zero_hours::numeric), ('completeness', d.completeness)) AS v(attr, value);

INSERT INTO kb.domain VALUES ('heat', 'Діагностика індивідуальних теплових пунктів', 'kb.v_facts_heat');

-- 2. Словник понять
INSERT INTO kb.attribute (domain, attr, kind, unit, description) VALUES
 ('heat','q_load',          'measured','частка','Середня теплова потужність / номінальна'),
 ('heat','t_sup_avg',       'measured','°C',    'Середня температура подачі'),
 ('heat','dt_avg',          'measured','°C',    'Середня різниця температур подачі і зворотки'),
 ('heat','g_zero_hours',    'measured','год',   'Годин за добу з витратою < 0,5 м³/год'),
 ('heat','completeness',    'measured','частка','Частка годин доби з вимірами'),
 ('heat','data_ok',         'derived', NULL,    'Дані доби повні'),
 ('heat','data_gap',        'derived', NULL,    'Пропуск даних'),
 ('heat','circulation_stop','derived', NULL,    'Зупинка циркуляції теплоносія'),
 ('heat','pump_failure',    'derived', NULL,    'Відмова циркуляційного насоса'),
 ('heat','low_demand',      'derived', NULL,    'Низьке теплоспоживання (тепла погода)'),
 ('heat','supply_temp_low', 'derived', NULL,    'Недогрів теплоносія з боку тепломережі'),
 ('heat','repair_crew',     'action',  NULL,    'Аварійна бригада на ІТП'),
 ('heat','network_claim',   'action',  NULL,    'Претензія до теплопостачальника'),
 ('heat','reduce_supply',   'action',  NULL,    'Рекомендація знизити температурний графік'),
 ('heat','maintenance_ticket','action',NULL,    'Перевірити зв''язок і лічильник');

-- 3. Правила (пороги — орієнтовні; у звіті вкажіть джерело своїх порогів)
INSERT INTO kb.rule (rule_id, domain, conclusion, cf, priority, explanation, source) VALUES
 ('H01','heat','data_ok',         1.00,10,'Є щонайменше 75 % погодинних вимірів',            'Регламент диспетчерської'),
 ('H02','heat','data_gap',        1.00,10,'Менше 75 % погодинних вимірів',                   'Регламент диспетчерської'),
 ('H03','heat','circulation_stop',0.90, 5,'Витрата близька до нуля щонайменше 2 год',        'Інженер ІТП'),
 ('H04','heat','pump_failure',    0.80, 5,'Циркуляції немає, хоча подача гаряча',            'Інженер ІТП'),
 ('H05','heat','low_demand',      0.70, 5,'Мала різниця температур і мале навантаження за наявної циркуляції','Інженер ІТП'),
 ('H06','heat','supply_temp_low', 0.80, 5,'Температура подачі нижча за 60 °C',               'Температурний графік'),
 ('H07','heat','repair_crew',     0.90, 1,'Відмова насоса за повних даних — аварійна бригада','Регламент диспетчерської'),
 ('H08','heat','network_claim',   0.70, 1,'Недогрів за повних даних — претензія тепломережі','Договір теплопостачання'),
 ('H09','heat','reduce_supply',   0.60, 1,'Низьке споживання — знизити графік і заощадити', 'Енергоменеджер'),
 ('H10','heat','maintenance_ticket',0.60,1,'Пропуск даних — перевірити зв''язок',            'Регламент диспетчерської');
INSERT INTO kb.rule_condition (rule_id, attr, op, value) VALUES
 ('H01','completeness','>=',0.75), ('H02','completeness','<',0.75),
 ('H03','g_zero_hours','>=',2),
 ('H04','circulation_stop','is',NULL), ('H04','t_sup_avg','>=',60),
 ('H05','dt_avg','<',10), ('H05','q_load','<',0.4), ('H05','g_zero_hours','<',2),
 ('H06','t_sup_avg','<',60),
 ('H07','pump_failure','is',NULL), ('H07','data_ok','is',NULL),
 ('H08','supply_temp_low','is',NULL), ('H08','data_ok','is',NULL),
 ('H09','low_demand','is',NULL),
 ('H10','data_gap','is',NULL);

-- 4. Еталонні випадки
INSERT INTO kb.test_case VALUES
 ('H-T1','heat','Відмова насоса вранці'), ('H-T2','heat','Тепла погода'),
 ('H-T3','heat','Недогрів від тепломережі'), ('H-T4','heat','Норма');
INSERT INTO kb.test_fact (case_id, attr, value)
SELECT c, a, v FROM (VALUES
 ('H-T1','q_load',0.45),('H-T1','t_sup_avg',80),('H-T1','dt_avg',22),('H-T1','g_zero_hours',8),('H-T1','completeness',1),
 ('H-T2','q_load',0.2),('H-T2','t_sup_avg',70),('H-T2','dt_avg',6),('H-T2','g_zero_hours',0),('H-T2','completeness',1),
 ('H-T3','q_load',0.5),('H-T3','t_sup_avg',54),('H-T3','dt_avg',18),('H-T3','g_zero_hours',0),('H-T3','completeness',1),
 ('H-T4','q_load',0.75),('H-T4','t_sup_avg',80),('H-T4','dt_avg',25),('H-T4','g_zero_hours',0),('H-T4','completeness',1)) t(c,a,v);
INSERT INTO kb.test_expect (case_id, conclusion, expected, min_cf) VALUES
 ('H-T1','repair_crew',true,0.6), ('H-T1','reduce_supply',false,0),
 ('H-T2','reduce_supply',true,0.4), ('H-T2','repair_crew',false,0),
 ('H-T3','network_claim',true,0.5), ('H-T3','repair_crew',false,0),
 ('H-T4','repair_crew',false,0), ('H-T4','network_claim',false,0), ('H-T4','reduce_supply',false,0);
