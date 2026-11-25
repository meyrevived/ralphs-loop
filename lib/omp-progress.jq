# Condenses omp --mode json events into one human-readable line per meaningful event.
# Used as: jq -nRr --unbuffered -f omp-progress.jq
# Non-JSON lines are ignored. Output is kept short: full agent prose belongs in artifacts, not logs.
# ~ lines are thinking chunks, · lines are assistant prose chunks, … lines are stream heartbeats.

def clean:
    tostring
    | gsub("\r"; "")
    | gsub("\\s+"; " ")
    | .[0:280];

def tool_summary:
    if .toolName == "bash" then ((.args.command // "") | split("\n")[0] | .[0:180])
    elif (.toolName == "write" or .toolName == "edit" or .toolName == "read") then (.args.path // "")
    elif (.toolName == "grep" or .toolName == "glob") then (.args.pattern // "")
    elif .toolName == "web_search" then (.args.query // "")
    else ((.args.i // .args.description // .args.task // "") | tostring | .[0:160])
    end;

foreach inputs as $raw (
    {model: null, out: "", think: "", text: "", bytes: 0, streamedText: false};
    . as $s
    | (try ($raw | fromjson) catch null) as $e
    | ($s.bytes + ($raw | length) + 1) as $bytes
    | (($bytes / 131072 | floor) > ($s.bytes / 131072 | floor)) as $heartbeat
    | (if $e == null then $s | .out = ""
      elif $e.type == "message_start" and $e.message.role == "assistant" then
        ($e.message.provider // "?") + "/" + ($e.message.model // "?") as $m
        | if $s.model == $m then $s | .out = "" | .think = "" | .text = "" | .streamedText = false
          else {model: $m, out: ("● " + $m), think: "", text: "", bytes: $s.bytes, streamedText: false} end
      elif $e.type == "message_update" and $e.assistantMessageEvent.type == "thinking_start" then
        $s | .think = "" | .out = ""
      elif $e.type == "message_update" and $e.assistantMessageEvent.type == "thinking_delta" then
        ($s.think + ($e.assistantMessageEvent.delta // "")) as $t
        | if ($t | length) >= 280 then $s | .think = "" | .out = ("~ " + ($t | clean))
          else $s | .think = $t | .out = "" end
      elif $e.type == "message_update" and $e.assistantMessageEvent.type == "thinking_end" then
        if ($s.think | length) > 0 then $s | .think = "" | .out = ("~ " + ($s.think | clean))
          else $s | .out = "" end
      elif $e.type == "message_update" and $e.assistantMessageEvent.type == "text_delta" then
        ($s.text + ($e.assistantMessageEvent.delta // "")) as $t
        | if ($t | length) >= 280 then $s | .text = "" | .streamedText = true | .out = ("· " + ($t | clean))
          else $s | .text = $t | .streamedText = true | .out = "" end
      elif $e.type == "message_update" and $e.assistantMessageEvent.type == "text_end" then
        if ($s.text | length) > 0 then $s | .text = "" | .out = ("· " + ($s.text | clean))
          else $s | .out = "" end
      elif $e.type == "tool_execution_start" then
        ($e | tool_summary) as $summary
        | $s | .out = ("→ " + ($e.toolName // "tool") + (if ($summary | length) > 0 then " " + $summary else "" end))
      elif $e.type == "tool_execution_end" and $e.isError then
        (($e.result.content // []) | if type == "array" then map(.text // "") | join(" ") else tostring end) as $text
        | $s | .out = ("✗ " + ($e.toolName // "tool") + ": " + ($text | clean))
      elif $e.type == "message_end" and $e.message.role == "assistant" then
        ([$e.message.content[]? | select(.type == "text") | .text] | join(" ")) as $text
        | if ($s.text | length) > 0 then $s | .text = "" | .out = ("· " + ($s.text | clean))
          elif ($s.streamedText | not) and ($text | length) > 0 then $s | .out = ("· " + ($text | clean))
          else $s | .out = "" end
      elif $e.type == "turn_end" and $e.message.role == "assistant" then
        $e.message.usage as $u
        | if $u then
            (($u.cost.total // 0) * 1000000 | round / 1000000) as $cost
            | $s | .out = ("✓ turn: \($u.input // 0) in / \($u.output // 0) out tokens ($\($cost))" + (if (($u.cacheWrite // 0) + ($u.cacheRead // 0)) > 0 then " [cache w=\($u.cacheWrite // 0) r=\($u.cacheRead // 0)]" else "" end))
          else $s | .out = "" end
      elif $e.type == "error" then
        $s | .out = ("✗ error: " + (($e.error // $e.message // "unknown") | clean))
      else $s | .out = "" end) as $r
    | if ($r.out == "") and $heartbeat then
        $r | .out = ("… " + ((($bytes / 1024) | floor | tostring) + " kB streamed"))
      else $r end
    | .bytes = $bytes;
    select(.out != "") | .out
)
