# Condenses `omp -p --mode json --print-thoughts` NDJSON events into one short line per meaningful
# event for live terminal progress. Full agent prose belongs in phase artifacts, not stdout logs.
#
# Invocation (from lib/agent.sh:ralph_omp):
#   jq -nRr --unbuffered -f omp-progress.jq
#   (-n: drive via `inputs`; -R: raw lines so non-JSON noise is skipped safely; -r: unquoted output;
#    --unbuffered: flush each line immediately.)
#
# Output prefixes:
#   ● <provider>/<model>  active assistant model (emitted on change)
#   ~ <text>              thinking chunk (buffered to 280 chars or flushed at thinking_end)
#   · <text>              assistant prose chunk (buffered to 280 chars or flushed at text_end/message_end)
#   → <tool> [summary]    tool invocation start
#   ✗ <tool>: <text>      failed tool execution (isError: true) or top-level error event
#   ✓ turn: ...           per-turn token usage, rounded USD cost, and cache read/write counts
#   … <N> kB streamed     silent-stream heartbeat every 128 KiB (131072 bytes) of raw input

# Normalize arbitrary text to a single compact line (strip CR, collapse whitespace, cap at 280 chars).
def clean:
    tostring
    | gsub("\r"; "")
    | gsub("\\s+"; " ")
    | .[0:280];

# Extract a short single-line argument preview for a tool_execution_start event.
# Unknown tools fall back to the first present of .args.i (omp intent), .args.description, .args.task.
def tool_summary:
    if .toolName == "bash" then ((.args.command // "") | split("\n")[0] | .[0:180])
    elif (.toolName == "write" or .toolName == "edit" or .toolName == "read") then (.args.path // "")
    elif (.toolName == "grep" or .toolName == "glob") then (.args.pattern // "")
    elif .toolName == "web_search" then (.args.query // "")
    else ((.args.i // .args.description // .args.task // "") | tostring | .[0:160])
    end;

# Stream state machine:
#   model        last emitted "<provider>/<model>" to suppress repeat headers
#   out          line to emit for the current input (empty suppresses output)
#   think, text  pending thinking/prose delta buffers (flushed at >=280 chars or *_end)
#   bytes        cumulative raw input size (+1 per stripped newline) for 128 KiB heartbeats
#   streamedText true once any text_delta arrives in the current assistant message, so
#                message_end only falls back to .message.content when no deltas were streamed
foreach inputs as $raw (
    {model: null, out: "", think: "", text: "", bytes: 0, streamedText: false};
    . as $s
    | (try ($raw | fromjson) catch null) as $e
    | ($s.bytes + ($raw | length) + 1) as $bytes
    # Emit a heartbeat when cumulative input crosses a 128 KiB boundary on an otherwise silent event.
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
      # Flush any buffered tail text; if no text_delta events arrived, fall back to .message.content.
      elif $e.type == "message_end" and $e.message.role == "assistant" then
        ([$e.message.content[]? | select(.type == "text") | .text] | join(" ")) as $text
        | if ($s.text | length) > 0 then $s | .text = "" | .out = ("· " + ($s.text | clean))
          elif ($s.streamedText | not) and ($text | length) > 0 then $s | .out = ("· " + ($text | clean))
          else $s | .out = "" end
      # Round total USD cost to 6 decimal places; include cache counters only when non-zero.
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
