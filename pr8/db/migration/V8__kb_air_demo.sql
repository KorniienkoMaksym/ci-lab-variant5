-- V8__kb_air_demo.sql — база знань розбору: діагностика станцій якості повітря (домен 'air')

-- 1. Факти: подання перетворює погодинні виміри airq.measurement на добові ознаки станції.
--    Одна строка = один факт (day, obj, attr, value). Доба — за київським часом.
CREATE VIEW kb.v_facts_air AS
WITH h AS (                                         -- погодинні значення з кодом станції
  SELECT st.code AS obj, m.pollutant_code AS pc, m.measured_at, m.value,
         (m.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day
  FROM airq.measurement m
  JOIN airq.sensor  s  ON s.sensor_id  = m.sensor_id
  JOIN airq.station st ON st.station_id = s.station_id
  WHERE m.pollutant_code IN ('PM2.5', 'PM10')),
j AS (                                              -- найбільша зміна PM2.5 між сусідніми годинами за добу
  SELECT obj, day, max(jump) AS max_jump
  FROM (SELECT obj, day, abs(value - lag(value) OVER (PARTITION BY obj ORDER BY measured_at)) AS jump
        FROM h WHERE pc = 'PM2.5') x
  GROUP BY obj, day),
cal AS (                                            -- календар: усі доби × усі станції
  SELECT st.code AS obj, d::date AS day
  FROM airq.station st,
       generate_series((SELECT min(day) FROM h), (SELECT max(day) FROM h), interval '1 day') d),
daily AS (
  SELECT c.obj, c.day,
         avg(h.value) FILTER (WHERE h.pc = 'PM2.5')                   AS pm25_24h,
         avg(h.value) FILTER (WHERE h.pc = 'PM10')                    AS pm10_24h,
         stddev_samp(h.value) FILTER (WHERE h.pc = 'PM2.5')           AS pm25_std,
         count(h.value) FILTER (WHERE h.pc = 'PM2.5') / 24.0          AS completeness
  FROM cal c LEFT JOIN h ON h.obj = c.obj AND h.day = c.day
  GROUP BY c.obj, c.day),
city AS (                                           -- медіана PM2.5 по місту за добу
  SELECT day, percentile_cont(0.5) WITHIN GROUP (ORDER BY pm25_24h) AS city_median
  FROM daily WHERE pm25_24h IS NOT NULL GROUP BY day),
feat AS (
  SELECT d.obj, d.day, d.pm25_24h, d.pm10_24h, d.pm25_std, d.completeness,
         d.pm25_24h / nullif(d.pm10_24h, 0)                           AS pm_ratio,
         d.pm25_24h / nullif(ct.city_median, 0)                       AS city_ratio,
         j.max_jump                                                    AS pm25_max_jump,
         count(*) FILTER (WHERE d.pm25_24h > 15) OVER (PARTITION BY d.obj ORDER BY d.day
               RANGE BETWEEN INTERVAL '6 days' PRECEDING AND CURRENT ROW) AS exceed_days_7
  FROM daily d
  LEFT JOIN city ct ON ct.day = d.day
  LEFT JOIN j ON j.obj = d.obj AND j.day = d.day)
SELECT f.day, f.obj, v.attr, round(v.value::numeric, 3) AS value
FROM feat f
CROSS JOIN LATERAL (VALUES
  ('pm25_24h', f.pm25_24h), ('pm10_24h', f.pm10_24h), ('pm25_std', f.pm25_std),
  ('completeness', f.completeness), ('pm_ratio', f.pm_ratio), ('city_ratio', f.city_ratio),
  ('pm25_max_jump', f.pm25_max_jump), ('exceed_days_7', f.exceed_days_7::double precision)) AS v(attr, value);

INSERT INTO kb.domain VALUES ('air', 'Діагностика станцій моніторингу якості повітря', 'kb.v_facts_air');

-- 2. Словник понять
INSERT INTO kb.attribute (domain, attr, kind, unit, description) VALUES
 ('air','pm25_24h',          'measured','мкг/м³', 'Середньодобова концентрація PM2.5'),
 ('air','pm10_24h',          'measured','мкг/м³', 'Середньодобова концентрація PM10'),
 ('air','pm25_std',          'measured','мкг/м³', 'Стандартне відхилення погодинних PM2.5 за добу'),
 ('air','completeness',      'measured','частка', 'Частка годин доби з вимірами PM2.5 (0…1)'),
 ('air','pm_ratio',          'measured','—',      'Частка PM2.5 у PM10'),
 ('air','city_ratio',        'measured','—',      'Відношення PM2.5 станції до медіани по місту'),
 ('air','pm25_max_jump',     'measured','мкг/м³', 'Найбільша зміна PM2.5 між сусідніми годинами'),
 ('air','exceed_days_7',     'measured','діб',    'Кількість діб з PM2.5 > 15 за останні 7 діб'),
 ('air','pm25_exceed',       'derived', NULL,     'Перевищено добову настанову ВООЗ для PM2.5'),
 ('air','pm10_exceed',       'derived', NULL,     'Перевищено добову настанову ВООЗ для PM10'),
 ('air','data_ok',           'derived', NULL,     'Дані доби достатньо повні'),
 ('air','data_gap',          'derived', NULL,     'Пропуск даних'),
 ('air','signal_ok',         'derived', NULL,     'Сигнал датчика «живий» (значення змінюються)'),
 ('air','sensor_stuck',      'derived', NULL,     'Датчик «завис»'),
 ('air','sensor_spike',      'derived', NULL,     'Нефізичні стрибки показів'),
 ('air','persistent_episode','derived', NULL,     'Тривалий епізод забруднення'),
 ('air','local_source',      'derived', NULL,     'Локальне джерело поблизу станції'),
 ('air','combustion_source', 'derived', NULL,     'Джерело — продукти горіння'),
 ('air','public_alert',      'action',  NULL,     'Сповістити населення району'),
 ('air','inspection_request','action',  NULL,     'Направити запит екоінспекції'),
 ('air','maintenance_ticket','action',  NULL,     'Створити заявку сервісній бригаді');

-- 3. Правила (пороги PM — добові настанови ВООЗ 2021; решта — евристики, наведені для навчання)
INSERT INTO kb.rule (rule_id, domain, conclusion, cf, priority, explanation, source) VALUES
 ('A01','air','pm25_exceed',       1.00,10,'Середньодобова PM2.5 перевищує 15 мкг/м³',              'WHO AQG 2021'),
 ('A02','air','pm10_exceed',       1.00,10,'Середньодобова PM10 перевищує 45 мкг/м³',               'WHO AQG 2021'),
 ('A03','air','data_ok',           1.00,10,'Є щонайменше 75 % погодинних значень',                  'Регламент мережі'),
 ('A04','air','data_gap',          1.00,10,'Менше 75 % погодинних значень',                         'Регламент мережі'),
 ('A05','air','signal_ok',         1.00,10,'Погодинні значення змінюються протягом доби',           'Досвід експлуатації'),
 ('A06','air','sensor_stuck',      0.80, 5,'Значення майже не змінюються — датчик, імовірно, завис','Досвід експлуатації'),
 ('A07','air','sensor_spike',      0.60, 5,'Зміна понад 60 мкг/м³ за годину — імовірна завада',     'Досвід експлуатації'),
 ('A08','air','persistent_episode',0.80, 5,'Перевищення триває щонайменше 3 доби з 7',              'Експерт-еколог'),
 ('A09','air','local_source',      0.60, 5,'PM2.5 на станції більш ніж удвічі вище медіани міста','Експерт-еколог'),
 ('A10','air','combustion_source', 0.70, 5,'Частка PM2.5 у PM10 понад 0,7 — продукти горіння',      'Експерт-еколог'),
 ('A11','air','public_alert',      0.90, 1,'Тривалий епізод за достовірних даних — сповістити населення','Регламент міста'),
 ('A12','air','inspection_request',0.70, 1,'Локальне джерело за достовірних даних — перевірити підприємства поруч','Регламент міста'),
 ('A13','air','maintenance_ticket',0.90, 1,'Датчик завис — заявка на обслуговування',               'Регламент мережі'),
 ('A14','air','maintenance_ticket',0.60, 1,'Пропуск даних — перевірити живлення і зв''язок',        'Регламент мережі'),
 ('A15','air','maintenance_ticket',0.60, 1,'Стрибки показів — перевірити датчик',                   'Регламент мережі');

INSERT INTO kb.rule_condition (rule_id, attr, op, value) VALUES
 ('A01','pm25_24h','>',15),        ('A02','pm10_24h','>',45),
 ('A03','completeness','>=',0.75), ('A04','completeness','<',0.75),
 ('A05','pm25_std','>=',0.3),      ('A06','pm25_std','<',0.3),
 ('A07','pm25_max_jump','>',60),
 ('A08','pm25_exceed','is',NULL),  ('A08','exceed_days_7','>=',3),
 ('A09','pm25_exceed','is',NULL),  ('A09','city_ratio','>',2),
 ('A10','pm25_exceed','is',NULL),  ('A10','pm_ratio','>',0.7),
 ('A11','persistent_episode','is',NULL), ('A11','data_ok','is',NULL), ('A11','signal_ok','is',NULL),
 ('A12','local_source','is',NULL), ('A12','data_ok','is',NULL), ('A12','signal_ok','is',NULL),
 ('A13','sensor_stuck','is',NULL),
 ('A14','data_gap','is',NULL),
 ('A15','sensor_spike','is',NULL);

-- 4. Еталонні випадки: факти задано явно, очікувані висновки — від експерта
INSERT INTO kb.test_case VALUES
 ('T1','air','Зимовий смог: тривалий епізод, продукти горіння'),
 ('T2','air','Локальне джерело біля однієї станції'),
 ('T3','air','Завислий датчик'),
 ('T4','air','Перевищення, але неповні дані'),
 ('T5','air','Чисте повітря, справна станція'),
 ('T6','air','Стрибок показів через заваду');
INSERT INTO kb.test_fact (case_id, attr, value)
SELECT c, a, v FROM (VALUES
 ('T1','pm25_24h',38),('T1','pm10_24h',50),('T1','pm25_std',6),('T1','completeness',1),('T1','pm_ratio',0.76),('T1','city_ratio',1.1),('T1','pm25_max_jump',8),('T1','exceed_days_7',5),
 ('T2','pm25_24h',32),('T2','pm10_24h',55),('T2','pm25_std',9),('T2','completeness',1),('T2','pm_ratio',0.58),('T2','city_ratio',2.6),('T2','pm25_max_jump',15),('T2','exceed_days_7',1),
 ('T3','pm25_24h',12),('T3','pm10_24h',20),('T3','pm25_std',0),('T3','completeness',1),('T3','pm_ratio',0.6),('T3','city_ratio',1.0),('T3','pm25_max_jump',0),('T3','exceed_days_7',0),
 ('T4','pm25_24h',22),('T4','pm10_24h',30),('T4','pm25_std',4),('T4','completeness',0.42),('T4','pm_ratio',0.73),('T4','city_ratio',1.2),('T4','pm25_max_jump',6),('T4','exceed_days_7',4),
 ('T5','pm25_24h',8),('T5','pm10_24h',15),('T5','pm25_std',2),('T5','completeness',1),('T5','pm_ratio',0.53),('T5','city_ratio',0.9),('T5','pm25_max_jump',4),('T5','exceed_days_7',0),
 ('T6','pm25_24h',13),('T6','pm10_24h',21),('T6','pm25_std',22),('T6','completeness',1),('T6','pm_ratio',0.62),('T6','city_ratio',1.3),('T6','pm25_max_jump',96),('T6','exceed_days_7',0)
) t(c, a, v);
INSERT INTO kb.test_expect (case_id, conclusion, expected, min_cf) VALUES
 ('T1','public_alert',true,0.7), ('T1','combustion_source',true,0.7), ('T1','maintenance_ticket',false,0),
 ('T2','inspection_request',true,0.4), ('T2','public_alert',false,0),
 ('T3','maintenance_ticket',true,0.7), ('T3','public_alert',false,0),
 ('T4','public_alert',false,0), ('T4','maintenance_ticket',true,0.5),
 ('T5','public_alert',false,0), ('T5','maintenance_ticket',false,0), ('T5','inspection_request',false,0),
 ('T6','maintenance_ticket',true,0.3), ('T6','pm25_exceed',false,0);
