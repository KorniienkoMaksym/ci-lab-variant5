-- V7__kb_core.sql — ядро продукційної бази знань (однакове для всіх варіантів, НЕ змінюйте)
-- Схема kb: словник понять, правила, робоча пам'ять, журнал спрацювань, тести і машина виведення.
CREATE SCHEMA kb;

-- 1. Предметна область (домен) бази знань і подання, з якого беруться факти
CREATE TABLE kb.domain (
  domain      text PRIMARY KEY,                 -- 'air' — розбір, 'heat', 'waste'… — ваш варіант
  title       text NOT NULL,
  facts_view  text NOT NULL                     -- подання з колонками (day, obj, attr, value)
);

-- 2. Словник понять: усі атрибути, якими оперують правила
CREATE TABLE kb.attribute (
  domain      text NOT NULL REFERENCES kb.domain ON DELETE CASCADE,
  attr        text NOT NULL,
  kind        text NOT NULL CHECK (kind IN ('measured', 'derived', 'action')),
  unit        text,
  description text NOT NULL,
  PRIMARY KEY (domain, attr)
);

-- 3. Правила «ЯКЩО умова_1 І … І умова_n ТО висновок (CF)»
CREATE TABLE kb.rule (
  rule_id     text PRIMARY KEY,
  domain      text NOT NULL,
  conclusion  text NOT NULL,
  cf          numeric(3,2) NOT NULL CHECK (cf > 0 AND cf <= 1),
  priority    integer NOT NULL DEFAULT 0,
  explanation text NOT NULL,                    -- текст для пояснення висновку
  source      text NOT NULL,                    -- звідки знання: норматив, регламент, експерт
  FOREIGN KEY (domain, conclusion) REFERENCES kb.attribute (domain, attr)
);
CREATE TABLE kb.rule_condition (
  rule_id text NOT NULL REFERENCES kb.rule ON DELETE CASCADE,
  attr    text NOT NULL,
  op      text NOT NULL CHECK (op IN ('>', '>=', '<', '<=', '=', 'is')),
  value   numeric,
  PRIMARY KEY (rule_id, attr, op),
  CHECK ((op = 'is') = (value IS NULL))           -- 'is': виведений факт існує; інакше потрібен поріг
);

-- 4. Робоча пам'ять і журнал спрацювань
CREATE TABLE kb.fact (
  domain  text    NOT NULL,
  day     date    NOT NULL,
  obj     text    NOT NULL,                       -- об'єкт діагностики: станція, ІТП, контейнер…
  attr    text    NOT NULL,
  value   numeric,                                -- для виміряних фактів
  cf      numeric(4,3) NOT NULL DEFAULT 1,
  derived boolean NOT NULL DEFAULT false,
  PRIMARY KEY (domain, day, obj, attr)
);
CREATE TABLE kb.firing (
  domain    text    NOT NULL,
  day       date    NOT NULL,
  obj       text    NOT NULL,
  rule_id   text    NOT NULL REFERENCES kb.rule ON DELETE CASCADE,
  iteration integer NOT NULL,
  cf        numeric(4,3) NOT NULL,
  PRIMARY KEY (domain, day, obj, rule_id)
);

-- 5. Еталонні випадки (тести бази знань)
CREATE TABLE kb.test_case (
  case_id text PRIMARY KEY,
  domain  text NOT NULL REFERENCES kb.domain ON DELETE CASCADE,
  title   text NOT NULL
);
CREATE TABLE kb.test_fact (
  case_id text NOT NULL REFERENCES kb.test_case ON DELETE CASCADE,
  attr    text NOT NULL,
  value   numeric NOT NULL,
  PRIMARY KEY (case_id, attr)
);
CREATE TABLE kb.test_expect (
  case_id    text NOT NULL REFERENCES kb.test_case ON DELETE CASCADE,
  conclusion text NOT NULL,
  expected   boolean NOT NULL,                    -- true: висновок має бути; false: не повинно бути
  min_cf     numeric(4,3) NOT NULL DEFAULT 0,     -- для expected = true: мінімальна впевненість
  PRIMARY KEY (case_id, conclusion)
);

-- 6. Машина прямого виведення: цикл «розпізнавання — дія» над kb.fact
--    CF посилки = min CF умов; CF висновку = CF правила × CF посилки;
--    кілька правил з тим самим висновком: CF = 1 − ∏(1 − CF_i).
CREATE FUNCTION kb.forward_chain(p_domain text, max_iter integer DEFAULT 20)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE it integer := 0; changed integer;
BEGIN
  LOOP
    it := it + 1;
    WITH matched AS (                               -- РОЗПІЗНАВАННЯ
      SELECT f.day, f.obj, c.rule_id, min(f.cf) AS cf_premise, count(*) AS n_ok
      FROM kb.rule r
      JOIN kb.rule_condition c ON c.rule_id = r.rule_id
      JOIN kb.fact f ON f.domain = r.domain AND f.attr = c.attr
       AND CASE c.op WHEN '>'  THEN f.value >  c.value  WHEN '>=' THEN f.value >= c.value
                     WHEN '<'  THEN f.value <  c.value  WHEN '<=' THEN f.value <= c.value
                     WHEN '='  THEN f.value =  c.value  WHEN 'is' THEN f.derived END
      WHERE r.domain = p_domain
      GROUP BY f.day, f.obj, c.rule_id),
    conflict_set AS (                               -- правила, у яких виконано ВСІ умови
      SELECT m.day, m.obj, r.rule_id, round(r.cf * m.cf_premise, 3) AS cf
      FROM matched m JOIN kb.rule r USING (rule_id)
      WHERE m.n_ok = (SELECT count(*) FROM kb.rule_condition c2 WHERE c2.rule_id = m.rule_id)),
    logged AS (                                     -- ДІЯ 1: журнал (нове спрацювання або вищий CF)
      INSERT INTO kb.firing AS fr (domain, day, obj, rule_id, iteration, cf)
      SELECT p_domain, day, obj, rule_id, it, cf FROM conflict_set
      ON CONFLICT (domain, day, obj, rule_id) DO UPDATE
        SET cf = EXCLUDED.cf, iteration = EXCLUDED.iteration WHERE fr.cf < EXCLUDED.cf
      RETURNING 1)
    SELECT count(*) INTO changed FROM logged;
    -- ДІЯ 2: виведені факти з об'єднаним CF усіх правил з тим самим висновком
    INSERT INTO kb.fact AS f (domain, day, obj, attr, cf, derived)
    SELECT p_domain, fr.day, fr.obj, r.conclusion,
           CASE WHEN bool_or(fr.cf = 1) THEN 1
                ELSE round(1 - exp(sum(ln(greatest(1 - fr.cf, 0.001)))), 3) END, true
    FROM kb.firing fr JOIN kb.rule r USING (rule_id)
    WHERE fr.domain = p_domain
    GROUP BY fr.day, fr.obj, r.conclusion
    ON CONFLICT (domain, day, obj, attr) DO UPDATE SET cf = EXCLUDED.cf WHERE f.cf <> EXCLUDED.cf;
    EXIT WHEN changed = 0 OR it >= max_iter;
  END LOOP;
  RETURN it;
END $$;

-- 7. Виведення на даних: завантажити факти з подання домену за період і запустити цикл
CREATE FUNCTION kb.infer(p_domain text, p_from date, p_to date)
RETURNS TABLE (iterations integer, measured_facts bigint, firings bigint, derived_facts bigint)
LANGUAGE plpgsql AS $$
DECLARE v_view text; n integer;
BEGIN
  SELECT facts_view INTO v_view FROM kb.domain WHERE domain = p_domain;
  IF v_view IS NULL THEN RAISE EXCEPTION 'Домен % не зареєстровано в kb.domain', p_domain; END IF;
  DELETE FROM kb.firing WHERE domain = p_domain;
  DELETE FROM kb.fact   WHERE domain = p_domain;
  EXECUTE format('INSERT INTO kb.fact (domain, day, obj, attr, value)
                  SELECT %L, day, obj, attr, value FROM %s
                  WHERE day BETWEEN $1 AND $2 AND value IS NOT NULL', p_domain, v_view)
    USING p_from, p_to;
  n := kb.forward_chain(p_domain);
  RETURN QUERY SELECT n,
    (SELECT count(*) FROM kb.fact f WHERE f.domain = p_domain AND NOT f.derived),
    (SELECT count(*) FROM kb.firing fr WHERE fr.domain = p_domain),
    (SELECT count(*) FROM kb.fact f WHERE f.domain = p_domain AND f.derived);
END $$;

-- 8. Тести: кожен еталонний випадок — окремий «об'єкт» з фактами з kb.test_fact
CREATE FUNCTION kb.run_tests(p_domain text)
RETURNS TABLE (case_id text, conclusion text, expected boolean, actual_cf numeric, passed boolean)
LANGUAGE plpgsql AS $$
BEGIN
  DELETE FROM kb.firing f WHERE f.domain = p_domain;
  DELETE FROM kb.fact f   WHERE f.domain = p_domain;
  INSERT INTO kb.fact (domain, day, obj, attr, value)
  SELECT p_domain, date '2000-01-01', t.case_id, t.attr, t.value
  FROM kb.test_fact t JOIN kb.test_case c ON c.case_id = t.case_id
  WHERE c.domain = p_domain;
  PERFORM kb.forward_chain(p_domain);
  RETURN QUERY
  SELECT e.case_id, e.conclusion, e.expected, coalesce(f.cf, 0)::numeric,
         CASE WHEN e.expected THEN f.cf IS NOT NULL AND f.cf >= e.min_cf ELSE f.cf IS NULL END
  FROM kb.test_expect e JOIN kb.test_case c ON c.case_id = e.case_id
  LEFT JOIN kb.fact f ON f.domain = p_domain AND f.obj = e.case_id AND f.attr = e.conclusion AND f.derived
  WHERE c.domain = p_domain
  ORDER BY e.case_id, e.conclusion;
END $$;

-- 9. Пояснення «ЯК отримано висновок»: дерево правил від висновку до виміряних фактів
CREATE FUNCTION kb.explain(p_domain text, p_day date, p_obj text, p_conclusion text)
RETURNS TABLE (depth integer, attr text, rule_id text, cf numeric, explanation text)
LANGUAGE sql AS $$
  WITH RECURSIVE why (depth, attr, rule_id, path) AS (
    SELECT 1, r.conclusion, r.rule_id, ARRAY[r.rule_id]
    FROM kb.firing fr JOIN kb.rule r USING (rule_id)
    WHERE fr.domain = p_domain AND fr.day = p_day AND fr.obj = p_obj AND r.conclusion = p_conclusion
    UNION ALL
    SELECT w.depth + 1, r.conclusion, r.rule_id, w.path || r.rule_id
    FROM why w
    JOIN kb.rule_condition c ON c.rule_id = w.rule_id AND c.op = 'is'
    JOIN kb.rule r ON r.conclusion = c.attr AND r.domain = p_domain
    JOIN kb.firing fr ON fr.rule_id = r.rule_id AND fr.domain = p_domain AND fr.day = p_day AND fr.obj = p_obj
    WHERE NOT r.rule_id = ANY (w.path))
  SELECT DISTINCT w.depth, w.attr, w.rule_id, fr.cf, r.explanation || ' [' || string_agg(
           c.attr || ' ' || c.op || coalesce(' ' || c.value::text, ''), ' І ' ORDER BY c.attr) || ']'
  FROM why w JOIN kb.rule r USING (rule_id)
  JOIN kb.firing fr ON fr.rule_id = w.rule_id AND fr.domain = p_domain AND fr.day = p_day AND fr.obj = p_obj
  JOIN kb.rule_condition c ON c.rule_id = w.rule_id
  GROUP BY w.depth, w.attr, w.rule_id, fr.cf, r.explanation
  ORDER BY w.depth, w.rule_id;
$$;

-- 10. Перевірка цілісності бази правил
CREATE FUNCTION kb.check_rules(p_domain text)
RETURNS TABLE (problem text, rule_id text, detail text)
LANGUAGE sql AS $$
  -- умова посилається на поняття, якого немає в словнику
  SELECT 'невідоме поняття', c.rule_id, c.attr
  FROM kb.rule r JOIN kb.rule_condition c USING (rule_id)
  WHERE r.domain = p_domain
    AND NOT EXISTS (SELECT 1 FROM kb.attribute a WHERE a.domain = p_domain AND a.attr = c.attr)
  UNION ALL
  -- 'is' для виміряного поняття або порівняння з порогом для виведеного
  SELECT 'невідповідна операція', c.rule_id, c.attr || ' ' || c.op || ' (' || a.kind || ')'
  FROM kb.rule r JOIN kb.rule_condition c USING (rule_id)
  JOIN kb.attribute a ON a.domain = p_domain AND a.attr = c.attr
  WHERE r.domain = p_domain AND ((c.op = 'is') <> (a.kind <> 'measured'))
  UNION ALL
  -- висновок оголошено як виміряне поняття
  SELECT 'висновок — виміряне поняття', r.rule_id, r.conclusion
  FROM kb.rule r JOIN kb.attribute a ON a.domain = r.domain AND a.attr = r.conclusion
  WHERE r.domain = p_domain AND a.kind = 'measured'
  UNION ALL
  -- виведене поняття, яке жодне правило не виводить (недосяжна умова)
  SELECT 'недосяжне поняття', c.rule_id, c.attr
  FROM kb.rule r JOIN kb.rule_condition c USING (rule_id)
  WHERE r.domain = p_domain AND c.op = 'is'
    AND NOT EXISTS (SELECT 1 FROM kb.rule r2 WHERE r2.domain = p_domain AND r2.conclusion = c.attr)
  UNION ALL
  -- правило без умов
  SELECT 'правило без умов', r.rule_id, r.conclusion
  FROM kb.rule r WHERE r.domain = p_domain
    AND NOT EXISTS (SELECT 1 FROM kb.rule_condition c WHERE c.rule_id = r.rule_id)
  UNION ALL
  -- дублікати: однаковий висновок і однаковий набір умов
  SELECT 'дублікат', r1.rule_id, 'збігається з ' || r2.rule_id
  FROM kb.rule r1 JOIN kb.rule r2 ON r1.domain = r2.domain AND r1.conclusion = r2.conclusion AND r1.rule_id < r2.rule_id
  WHERE r1.domain = p_domain
    AND (SELECT array_agg(c.attr || c.op || coalesce(c.value::text, '') ORDER BY 1) FROM kb.rule_condition c WHERE c.rule_id = r1.rule_id)
      = (SELECT array_agg(c.attr || c.op || coalesce(c.value::text, '') ORDER BY 1) FROM kb.rule_condition c WHERE c.rule_id = r2.rule_id)
  UNION ALL
  -- цикл: поняття виводиться (через ланцюжок правил) саме з себе
  SELECT 'цикл', x.rule_id, x.chain FROM (
    WITH RECURSIVE dep (start_attr, attr, rule_id, chain, depth) AS (
      SELECT r.conclusion, c.attr, r.rule_id, r.rule_id, 1
      FROM kb.rule r JOIN kb.rule_condition c USING (rule_id)
      WHERE r.domain = p_domain AND c.op = 'is'
      UNION ALL
      SELECT d.start_attr, c.attr, d.rule_id, d.chain || ' ← ' || r.rule_id, d.depth + 1
      FROM dep d JOIN kb.rule r ON r.domain = p_domain AND r.conclusion = d.attr
      JOIN kb.rule_condition c ON c.rule_id = r.rule_id AND c.op = 'is'
      WHERE d.depth < 10)
    SELECT DISTINCT rule_id, chain FROM dep WHERE attr = start_attr) x;
$$;
