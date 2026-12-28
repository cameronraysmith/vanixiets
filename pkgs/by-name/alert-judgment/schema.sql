-- The database alert_judgments: what was found out about alerts.
-- The owner of an empty database applies this file once, in one transaction:
--   psql -X -v ON_ERROR_STOP=1 --single-transaction -d alert_judgments -f schema.sql
-- Members of the role alert_judge read the tables and call add_record, the
-- only way in. The words of the closed lists and the columns that
-- alert_judgment.py copies are those of the store's tables of the same names.

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'alert_judge') THEN
    CREATE ROLE alert_judge NOLOGIN;
  END IF;
END
$$;

CREATE TYPE judgment_about AS ENUM ('episodes', 'unreported');
CREATE TYPE judgment_answer AS ENUM ('yes', 'no', 'cannot_tell');
CREATE TYPE judgment_happened AS ENUM ('fault', 'planned_work', 'trial', 'nothing', 'not_found');
CREATE TYPE judgment_notice_flaw AS ENUM (
  'none', 'too_sensitive', 'looks_back', 'missing_read_as_value', 'repeats'
);
CREATE TYPE judgment_on_rule AS ENUM ('keep', 'change', 'merge', 'remove');
CREATE TYPE judgment_reading_on_rule AS ENUM ('keep', 'change', 'merge', 'remove', 'none');
CREATE TYPE judgment_judge_kind AS ENUM ('agent', 'person');

CREATE DOMAIN one_line AS text
  CONSTRAINT line_says_something CHECK (VALUE ~ '\S')
  CONSTRAINT line_is_one_line CHECK (VALUE !~ '[\u0001-\u001f\u007f-\u009f\u2028\u2029]');
CREATE DOMAIN episode_number AS text
  CONSTRAINT episode_number_form CHECK (VALUE ~ '^[0-9a-f]{16}$');

-- Whether nothing is left of a cause without the words that tell of an
-- alert's end. An ended alert says nothing about what made it fire.
CREATE FUNCTION tells_only_the_end(cause text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
  SELECT regexp_replace(
    translate(lower(cause), '_', ' '),
    '\m[0-9]*('
    || 'the|an?|this|that|it|its|itself|self|own|auto|automatically|and|but|so|because|when|then|just|only|simply|'
    || 'was|were|is|are|be|been|has|have|had|did|does|'
    || 'by|on|of|after|at|in|within|about|again|no|not|longer|more|any|later|ago|'
    || 'alerts?|alarms?|episodes?|notices?|rules?|conditions?|clock|windows?|timer|'
    || 'end|ends|ended|ending|over|ran|run|runs|out|expired?|expires|expiry|time|times|timed|timeouts?|'
    || 'pass|passed|passes|elapsed|lapsed|resolved?|resolves|clear|clears|cleared|closed?|closes|'
    || 'stop|stops|stopped|fired?|fires|firing|gone|go|goes|went|away|disappeared|vanished|'
    || 's|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?|d|days?|weeks?|utc'
    || ')?\M|[[:space:][:punct:]]',
    '', 'g'
  ) = ''
$$;

-- cause is the number of the first judgment of the same cause, its own where
-- it stands alone; judgments of one cause are added and replaced together.
CREATE TABLE judgment (
  judgment bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  about judgment_about NOT NULL,
  what one_line,
  span_from timestamptz,
  span_to timestamptz,
  wanted one_line,
  "real" judgment_answer NOT NULL,
  needed_action judgment_answer NOT NULL,
  happened judgment_happened NOT NULL,
  notice_flaw judgment_notice_flaw NOT NULL,
  repeats episode_number,
  cause bigint NOT NULL REFERENCES judgment,
  cause_text one_line NOT NULL,
  done one_line,
  rule one_line,
  on_rule judgment_on_rule,
  keep_reason one_line,
  rule_link one_line,
  merge_into one_line,
  judge one_line NOT NULL,
  judge_kind judgment_judge_kind NOT NULL,
  account name NOT NULL,
  judged_at timestamptz NOT NULL,
  replaces bigint REFERENCES judgment,
  CONSTRAINT judgment_replaced_once UNIQUE (replaces),
  CONSTRAINT cause_tells_more_than_the_end CHECK (NOT tells_only_the_end(cause_text)),
  CONSTRAINT nothing_is_not_real CHECK (NOT (happened = 'nothing' AND "real" = 'yes')),
  CONSTRAINT repeats_names_an_episode CHECK (
    (notice_flaw = 'repeats') = (repeats IS NOT NULL)
  ),
  CONSTRAINT unreported_has_what_and_span CHECK (
    CASE about
      WHEN 'unreported' THEN num_nulls(what, span_from, span_to) = 0
      ELSE num_nonnulls(what, span_from, span_to, wanted) = 0
    END
  ),
  CONSTRAINT span_runs_forward CHECK (
    span_from < span_to AND isfinite(span_from) AND isfinite(span_to)
  ),
  CONSTRAINT episodes_have_a_rule CHECK (about = 'unreported' OR rule IS NOT NULL),
  CONSTRAINT rule_is_decided_on CHECK ((rule IS NULL) = (on_rule IS NULL)),
  CONSTRAINT keep_has_a_reason CHECK (
    (on_rule IS NOT DISTINCT FROM 'keep') = (keep_reason IS NOT NULL)
  ),
  CONSTRAINT change_has_a_link CHECK (
    coalesce(on_rule IN ('change', 'remove'), false) = (rule_link IS NOT NULL)
  ),
  CONSTRAINT link_is_one_word CHECK (rule_link !~ '\s'),
  CONSTRAINT merge_names_another_rule CHECK (
    (on_rule IS NOT DISTINCT FROM 'merge') = (merge_into IS NOT NULL)
    AND merge_into IS DISTINCT FROM coalesce(rule, '')
  )
);

CREATE TABLE judgment_episode (
  judgment bigint NOT NULL REFERENCES judgment,
  episode episode_number NOT NULL,
  PRIMARY KEY (judgment, episode)
);
CREATE INDEX ON judgment_episode (episode);

-- blind: neither reader knew the other's answer or a hint of it. Only such
-- pairs tell how often two readers agree.
CREATE TABLE judgment_reading (
  reading bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  judgment bigint NOT NULL REFERENCES judgment,
  "real" judgment_answer NOT NULL,
  needed_action judgment_answer NOT NULL,
  happened judgment_happened NOT NULL,
  notice_flaw judgment_notice_flaw NOT NULL,
  repeats episode_number,
  on_rule judgment_reading_on_rule NOT NULL,
  reason one_line NOT NULL,
  reader one_line NOT NULL,
  account name NOT NULL,
  read_at timestamptz NOT NULL,
  blind boolean NOT NULL,
  CONSTRAINT cause_tells_more_than_the_end CHECK (NOT tells_only_the_end(reason)),
  CONSTRAINT nothing_is_not_real CHECK (NOT (happened = 'nothing' AND "real" = 'yes')),
  CONSTRAINT repeats_names_an_episode CHECK (
    (notice_flaw = 'repeats') = (repeats IS NOT NULL)
  )
);

-- An episode is judged by a judgment that none replaces.
CREATE VIEW judged_episode AS
  SELECT e.episode, e.judgment
  FROM judgment_episode e
  WHERE NOT EXISTS (SELECT FROM judgment later WHERE later.replaces = e.judgment);

CREATE FUNCTION insert_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION '% is insert only: a better judgment names the one it replaces', TG_TABLE_NAME;
END
$$;
CREATE TRIGGER insert_only BEFORE UPDATE OR DELETE OR TRUNCATE ON judgment
  FOR EACH STATEMENT EXECUTE FUNCTION insert_only();
CREATE TRIGGER insert_only BEFORE UPDATE OR DELETE OR TRUNCATE ON judgment_episode
  FOR EACH STATEMENT EXECUTE FUNCTION insert_only();
CREATE TRIGGER insert_only BEFORE UPDATE OR DELETE OR TRUNCATE ON judgment_reading
  FOR EACH STATEMENT EXECUTE FUNCTION insert_only();

-- Adds one record and returns the numbers of its rows. A reading has the
-- columns of its table. The judgments of one cause come together: the entry has
-- what they share, and "parts" the rest of each.
CREATE FUNCTION add_record(entry jsonb) RETURNS bigint[]
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  reading_fields constant text[] := ARRAY[
    'record', 'judgment', 'real', 'needed_action', 'happened', 'notice_flaw', 'repeats', 'on_rule', 'reason',
    'reader', 'blind'];
  cause_fields constant text[] := ARRAY[
    'record', 'cause_text', 'happened', 'done', 'judge', 'judge_kind', 'parts'];
  part_fields constant text[] := ARRAY[
    'about', 'episodes', 'what', 'span_from', 'span_to', 'wanted', 'real', 'needed_action', 'notice_flaw',
    'repeats', 'rule', 'on_rule', 'keep_reason', 'rule_link', 'merge_into', 'replaces'];
  at_time timestamptz;
  unknown text;
  part jsonb;
  episodes text[];
  judged record;
  given_judgment bigint := (entry ->> 'judgment')::bigint;
  replaced bigint[];
  standing text;
  number bigint;
  numbers bigint[] := '{}';
BEGIN
  -- Under another isolation level the checks below would not see what a
  -- caller that held the lock before this one has added.
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'add_record runs only in a transaction that is read committed';
  END IF;
  LOCK TABLE judgment IN SHARE ROW EXCLUSIVE MODE;
  at_time := clock_timestamp();

  IF entry ->> 'record' IS NULL OR entry ->> 'record' NOT IN ('judgment', 'reading') THEN
    RAISE EXCEPTION 'a record is a judgment or a reading';
  END IF;
  SELECT string_agg(key, ', ' ORDER BY key) INTO unknown
    FROM jsonb_object_keys(entry) AS key
    WHERE key <> ALL (CASE entry ->> 'record' WHEN 'reading' THEN reading_fields ELSE cause_fields END);
  IF unknown IS NOT NULL THEN
    RAISE EXCEPTION 'the caller cannot set: %', unknown;
  END IF;

  IF entry ->> 'record' = 'reading' THEN
    IF EXISTS (
      SELECT FROM judgment
      WHERE judgment.judgment = given_judgment
        AND lower(btrim(judge)) = lower(btrim(entry ->> 'reader'))
    ) THEN
      RAISE EXCEPTION 'the session that judged cannot give the second reading of its own judgment';
    END IF;
    IF EXISTS (
      SELECT FROM judgment_episode e
      WHERE e.judgment = given_judgment AND e.episode = entry ->> 'repeats'
    ) THEN
      RAISE EXCEPTION 'an episode cannot repeat itself: the repeated one is not among those judged';
    END IF;
    INSERT INTO judgment_reading (
      judgment, "real", needed_action, happened, notice_flaw, repeats, on_rule, reason, reader, account, read_at,
      blind
    ) VALUES (
      given_judgment,
      (entry ->> 'real')::judgment_answer,
      (entry ->> 'needed_action')::judgment_answer,
      (entry ->> 'happened')::judgment_happened,
      (entry ->> 'notice_flaw')::judgment_notice_flaw,
      entry ->> 'repeats',
      (entry ->> 'on_rule')::judgment_reading_on_rule,
      entry ->> 'reason',
      entry ->> 'reader',
      session_user,
      at_time,
      (entry ->> 'blind')::boolean
    ) RETURNING reading INTO number;
    RETURN ARRAY[number];
  END IF;

  IF jsonb_typeof(entry -> 'parts') IS DISTINCT FROM 'array' OR entry -> 'parts' = '[]' THEN
    RAISE EXCEPTION 'a cause has at least one judgment';
  END IF;
  SELECT coalesce(array_agg((value ->> 'replaces')::bigint), '{}') INTO replaced
    FROM jsonb_array_elements(entry -> 'parts') WHERE value ->> 'replaces' IS NOT NULL;

  FOR part IN SELECT value FROM jsonb_array_elements(entry -> 'parts') LOOP
    SELECT string_agg(key, ', ' ORDER BY key) INTO unknown
      FROM jsonb_object_keys(part) AS key WHERE key <> ALL (part_fields);
    IF unknown IS NOT NULL THEN
      RAISE EXCEPTION 'the caller cannot set: %', unknown;
    END IF;
    episodes := NULL;
    IF jsonb_typeof(part -> 'episodes') = 'array' THEN
      SELECT array_agg(DISTINCT value) INTO episodes FROM jsonb_array_elements_text(part -> 'episodes');
    END IF;
    IF (part ->> 'about' = 'episodes') <> (episodes IS NOT NULL) THEN
      RAISE EXCEPTION 'a judgment about episodes names at least one, and any other names none';
    END IF;
    IF part ->> 'repeats' = ANY (episodes) THEN
      RAISE EXCEPTION 'an episode cannot repeat itself: the repeated one is not among those judged';
    END IF;
    IF EXISTS (SELECT FROM judgment_episode e WHERE e.judgment = ANY (numbers) AND e.episode = ANY (episodes)) THEN
      RAISE EXCEPTION 'two judgments of this cause name the same episode';
    END IF;
    SELECT count(*) AS episodes, string_agg(DISTINCT j.judgment::text, ', ') AS judgments INTO judged
      FROM judged_episode j
      WHERE j.episode = ANY (episodes) AND j.judgment <> ALL (replaced);
    IF judged.episodes > 0 THEN
      RAISE EXCEPTION 'already judged: % of these episodes, by judgment %; a better judgment names the one it replaces',
        judged.episodes, judged.judgments;
    END IF;

    number := nextval(pg_get_serial_sequence('judgment', 'judgment'));
    numbers := numbers || number;
    INSERT INTO judgment (
      judgment, about, what, span_from, span_to, wanted, "real", needed_action, happened, notice_flaw, repeats,
      cause, cause_text, done, rule, on_rule, keep_reason, rule_link, merge_into, judge, judge_kind, account,
      judged_at, replaces
    ) OVERRIDING SYSTEM VALUE VALUES (
      number,
      (part ->> 'about')::judgment_about,
      part ->> 'what',
      (part ->> 'span_from')::timestamptz,
      (part ->> 'span_to')::timestamptz,
      part ->> 'wanted',
      (part ->> 'real')::judgment_answer,
      (part ->> 'needed_action')::judgment_answer,
      (entry ->> 'happened')::judgment_happened,
      (part ->> 'notice_flaw')::judgment_notice_flaw,
      part ->> 'repeats',
      numbers[1],
      entry ->> 'cause_text',
      entry ->> 'done',
      part ->> 'rule',
      (part ->> 'on_rule')::judgment_on_rule,
      part ->> 'keep_reason',
      part ->> 'rule_link',
      part ->> 'merge_into',
      entry ->> 'judge',
      (entry ->> 'judge_kind')::judgment_judge_kind,
      session_user,
      at_time,
      (part ->> 'replaces')::bigint
    );
    INSERT INTO judgment_episode (judgment, episode) SELECT number, unnest(episodes);
  END LOOP;

  SELECT string_agg(j.judgment::text, ', ' ORDER BY j.judgment) INTO standing
    FROM judgment j
    WHERE j.cause IN (SELECT old.cause FROM judgment old WHERE old.judgment = ANY (replaced))
      AND NOT EXISTS (SELECT FROM judgment later WHERE later.replaces = j.judgment);
  IF standing IS NOT NULL THEN
    RAISE EXCEPTION 'the old cause would keep judgment %; replace all of its judgments in one call', standing;
  END IF;
  RETURN numbers;
END
$$;

REVOKE ALL ON FUNCTION add_record(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION add_record(jsonb) TO alert_judge;
GRANT SELECT ON judgment, judgment_episode, judgment_reading, judged_episode TO alert_judge;
