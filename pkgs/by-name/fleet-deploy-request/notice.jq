# The fleet-deploy notice of one requests.jsonl record, posted by
# fleet-deploy-notify. A refused target that is not a machine is shown as
# received, quoted as the request command quotes it in the reason. A record
# without a verb is a deploy.
(.machine // (.target | if . == null then "?" else tojson end)) as $target
| (if .steering then " with the steering key" else "" end) as $key
| if .verb == "release" then
    "\(.outcome): \(.requester)\($key) asked to release \($target) (session \(.session // "none")): \(.reason)"
  else
    "\(.outcome): \(.requester)\($key) asked to deploy \($target) at \(.commit // "main") (session \(.session // "none")): \(.reason)"
  end
