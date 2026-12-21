```toml
key = "logic-no-xctest-on-local-machine"
kind = "logic"
state = "active"
version = "v-c6076e0cd9e5ac0e"
seq = 2
author = "worker:work"
human = false
adr = false
title = "swift test cannot run on the local CM machine (no XCTest)"
short = "CommandLineTools only; verify via a temp harness"
at = 2026-12-21T19:58:47Z
```

The local machine has only /Library/Developer/CommandLineTools (no Xcode), so XCTest is missing and swift test fails to compile every test file (the checks line is known_red). swift build works. To verify logic, copy the needed sources plus the test file into a temp executable package that depends on .build/checkouts/swift-sdk, with a tiny XCTAssert shim.
