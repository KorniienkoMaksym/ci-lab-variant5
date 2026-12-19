SET client_encoding = 'UTF8';
SET search_path = airq, public;
-- k01. База правил у читабельному вигляді «ЯКЩО … ТО …»
SELECT r.rule_id,
       'ЯКЩО ' || string_agg(c.attr || ' ' || c.op || coalesce(' ' || c.value::text, ''), ' І ' ORDER BY c.attr)
       || ' ТО ' || r.conclusion AS rule_text,
       r.cf, r.priority, r.source
FROM kb.rule r JOIN kb.rule_condition c USING (rule_id)
WHERE r.domain = 'air'
GROUP BY r.rule_id, r.conclusion, r.cf, r.priority, r.source
ORDER BY r.rule_id;
