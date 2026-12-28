SELECT state, rule, instance, severity, fired_at, told_person_at, CASE WHEN state = 'ended' THEN ts END AS ended_at
FROM (
  SELECT rule, instance, severity, fired_at, ts,
    CASE WHEN state = 'fired' THEN 'open' ELSE 'ended' END AS state,
    max(told) OVER (PARTITION BY rule, instance, fired_at) AS told_person_at,
    row_number() OVER (PARTITION BY rule, instance ORDER BY CASE WHEN state = 'told' THEN 1 ELSE 0 END, ts DESC) AS place
  FROM (
    SELECT CAST("rule" AS STRING) AS rule, coalesce(CAST("instance" AS STRING), '') AS instance, "severity" AS severity,
      "state" AS state, "fired_at" AS fired_at, "told_person_at" AS told, "ts" AS ts
    FROM "alert_event" WHERE "audience" = 'agents' AND "ts" >= now() - INTERVAL '30 days'
  ) AS rows_for_agents
) AS newest
WHERE place = 1 AND (state = 'open' OR ts >= now() - INTERVAL '1 day')
ORDER BY state DESC, fired_at
