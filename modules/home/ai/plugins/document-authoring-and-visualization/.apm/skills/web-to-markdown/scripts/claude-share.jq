# Input: a claude.ai /api/chat_snapshots/<uuid> response. Output: markdown, one section per message.
"# \(.snapshot_name)\n",
"- Source: https://claude.ai/share/\(.uuid)",
(if .conversation_uuid then "- Conversation: \(.conversation_uuid)" else empty end),
"- Messages: \(.chat_messages|length), \(.chat_messages[0].created_at) to \(.chat_messages[-1].created_at)\n",
(.chat_messages[] |
  "---\n\n## \(if .sender=="human" then "User" else "Claude" end) (\(.created_at))\n",
  (.content[] |
    if .type=="text" then .text+"\n"
    elif .type=="tool_use" then
      "> Tool: `\(.name)`\(if .message then " — \(.message)" else "" end)"
      + (if .input then "\n>\n> ```json\n> \(.input|tojson)\n> ```" else "" end) + "\n"
    elif .type=="tool_result" and (.content|length)>0 then
      "<details><summary>Result</summary>\n\n```\n\([.content[]|.text? // tojson]|join("\n"))\n```\n</details>\n"
    else empty end))
