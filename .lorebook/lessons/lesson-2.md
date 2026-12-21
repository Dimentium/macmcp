```toml
key = "lesson-2"
kind = "lesson"
number = 2
state = "active"
version = "v-d553e1fd19ded28a"
seq = 1
author = "analyst"
human = false
adr = false
title = "role: analyst"
short = "When a deploy failure belongs exclusively to CM's external configuration, escalate it to the person. The replan interface rejects empty plans and cannot express an external configuration fix. Do not invent a repository change to satisfy validation."
cue_role = "analyst"
at = 2026-12-21T20:49:03Z
```

Cue: role: analyst
Lesson: When a deploy failure belongs exclusively to CM's external configuration, escalate it to the person. The replan interface rejects empty plans and cannot express an external configuration fix. Do not invent a repository change to satisfy validation.
Evidence: r5#01 confirmed that CM omitted the required --app argument. The repository caller supplies it correctly. Replan rejected the empty ticket list with plan.empty.

