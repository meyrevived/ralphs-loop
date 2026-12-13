# Resuming From an Existing Ledger

Part of `skill://subagent-driven-development`. This plan's workspace already has a ledger at `<workspace>/progress.md`.

If the ledger's first line names your plan file, tasks with a `Task <N>: complete` line are DONE — do not re-dispatch them; resume at the first task without one. A task whose last line is a fix round is mid-loop: resume the loop at the next round. A ledger whose first line names a different plan file is another plan's progress: leave it in place and start your own, fresh.

Because this fork never commits, "complete" means the task's files are in the working tree and its review came back clean — not that a commit exists. Confirm the files named by the completed task still exist before trusting the line. If they were lost (`git clean -fdx`, a reset, a new checkout), re-dispatch the task rather than assuming its work survived.
