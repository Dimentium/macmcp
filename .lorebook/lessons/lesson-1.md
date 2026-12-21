```toml
key = "lesson-1"
kind = "lesson"
number = 1
state = "active"
version = "v-92b71b463a161acc"
seq = 1
author = "analyst"
human = false
adr = false
title = "role: analyst"
short = "Check who owns a failing deploy invocation before planning a repository fix. When only CM's deploy setting can fix it, leave the deploy blocked for the person."
cue_role = "analyst"
at = 2026-12-21T20:48:04Z
```

Cue: role: analyst
Lesson: Check who owns a failing deploy invocation before planning a repository fix. When only CM's deploy setting can fix it, leave the deploy blocked for the person.
Evidence: r5#01 reproduced exit 2. scripts/create-release-dmg.sh:48 requires --app. scripts/notarize-local-app.sh:164 already supplies it. CM invokes the helper without arguments. Neither project repository owns that invocation.

