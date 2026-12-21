# Known Issues

This is the current engineering issue register for MacMCP. It records remaining
delivery and reliability gaps without account addresses, credentials, or
personal data.

## Deferred Verification

- MacMCP 0.2.37 is published and installed. Automated update coverage and local
  reply-draft creation acceptance passed, including recipients, threading
  headers, source read state, and absence of a Sent copy. One test draft remains
  in Drafts with a reserved `.invalid` recipient and is visible after upgrade.
  ChatGPT schema refresh and exact-revision live update acceptance remain
  pending; the current connected tool surface does not expose the reply action.
  Both Swift suites pass (220 tests each), the pinned patched mail sidecar
  builds, Apple notarization was accepted, and the local release gate passed
  for 22 tools.
- Refresh the in-chat MacMCP connection before remote acceptance. The
  `mail_server_info` call failed in the current session after the Cask upgrade;
  local STDIO acceptance passes for both configured mail accounts, all 22
  tools, Calendar, and Reminders.
- Local recipient-aware managed-draft acceptance passed on MacMCP 0.2.34: an
  iCloud draft with To/Cc/Bcc addresses under `example.invalid` was updated
  using the exact revision and all three addresses remained searchable. The
  draft was not sent. The connected ChatGPT MCP descriptor still shows the
  stale pre-0.2.34 recipient-free schema; refresh that connection, then repeat
  create/update acceptance through ChatGPT without sending the draft.
- Recheck remote ChatGPT calls after the `0.2.15` response-size bound. A live
  `reminders.list` response with the old default of 100 items occupied about
  125 KiB because the untrusted-data envelope is intentionally present in both
  `content` and `structuredContent`; the connector then disabled the tool.
  The new filter measures the fully JSON-escaped public result and bounds it
  before JSON-RPC framing, while `reminders.list` now defaults to 10 items.
  The 12 KiB bound byte-cut a 25-message `mail.search` page, so ChatGPT
  reported invalid JSON. The bound is now 32 KB (a full 25-message page with
  non-ASCII subjects needs about 26 KB), and JSON results are reduced
  structurally (redundant search fields, long free text, then trailing list
  items) so they remain valid JSON. For `mail.search`, a shortened page
  advertises a continuation only when the next offset is at most 10,000.
  Beyond that limit, narrow the search by date. A root array that would
  lose items produces an explicit truncation notice.
  On 2026-12-21 a signed build of the fix passed a 25-message search, a
  follow-up `mail.read` by ID and a second page without duplicates, both
  locally on two accounts and through ChatGPT. The local responses did not need
  shortening. A fresh chat has completed consecutive mail calls
  through the same live tunnel. Start a new chat when an older chat has already
  disabled its connector; a branch may help because it creates a new chat, but
  is not a reliable repair for an already disabled tool session.

## Settings Window

- A reported ChatGPT Tunnel gear and iCloud account gear sometimes opened no
  editor. MacMCP 0.2.36 consolidates Settings editors into one item-driven
  sheet. The Swift suite and release acceptance pass; manual gear-click
  verification in the installed build remains pending.
- Local Bridge is shown as a live status row, but its switch is disabled. The
  menu-bar app does not yet expose an independent stop/start lifecycle that can
  be safely controlled from settings.
- Calendar and Reminders access switches are live. Their settings gears control
  separate default-off write gates and advanced recurrence/alert/location
  controls; the 0.2.32 release was visually verified on the configured
  production host.
- Saving mail-account configuration restarts the app-owned runtime so local
  IPC, STDIO, and the ChatGPT tunnel receive the same account set. This is
  intentional, but it is not an in-place account reload.
- The Update button is available only for a newer Homebrew Cask release. A
  source or ad-hoc install must be updated through its normal source workflow.

## Resolved Since The 2026-09-05 Audit

- MacMCP 0.2.37 is signed, notarized, published, and installed. Diagnostics
  report Mail, Calendar, Reminders, and tunnel ready. The release gate passes
  for both configured mail accounts, all 22 tools, Calendar, and Reminders.
  The reply-draft action, settings editor routing, and tunnel runtime details
  are included.
- GitHub Actions run 42287887241 passed the full macOS workflow, including
  Cask acceptance. The test cask is explicitly trusted, setup-go uses v7, and
  its unused root-level Go cache is disabled. The earlier Cask trust failure,
  Node runtime warning, and missing `go.sum` cache warning are resolved; only
  GitHub's general macOS arm64 capacity advisory remains.
- MacMCP 0.2.35 gives actionable guidance for empty `calendar.search` calls
  and retrieves wide-range matches by querying adjacent four-year EventKit
  windows. The installed local STDIO MCP path returned the three known `mvcr`
  matches for both the 2010–2026 range and 2025. The same release bundles
  `tunnel-client 0.0.19`, which restores supervised stdio MCP children after
  unexpected exits.

- MacMCP 0.2.34 fixes release-optimized validation of mail account and sidecar
  identifiers. The debug and optimized Swift suites both pass, and the signed
  Cask upgrade reaches a ready runtime and passes the local MCP reader gate.

- MacMCP 0.2.30 records an exact tunnel runtime lease and only reclaims a
  matching app-owned process after an interrupted restart. A same-profile
  process without that lease is left untouched and reported as unavailable.
- The source installer preserves and embeds a configured tunnel client when
  reusing its existing launch configuration. Source install and uninstall do
  not signal a runtime matched only by profile; a surviving exact configured
  client fails closed, and a foreign same-profile client is untouched. The
  isolated deployment acceptance verifies both operations against a live
  foreign client.
- Transient GitHub runner DNS failures while cloning/fetching pinned sidecar
  repositories retry twice before surfacing the original Git failure. The
  pinned origin, revision, and checksums are still independently verified.
- The release helper retries one ordinary app launch after a Cask upgrade when
  LaunchServices misses the initial request; the 0.2.30 local upgrade verified
  this recovery path.

- Reader sidecars cannot start through the direct production CLI path; data
  clients use the app-owned IPC/proxy path and per-client approval.
- Sidecars restart with bounded backoff, retain the private mail config for the
  runtime lifetime, reconnect the router, and surface restart counts.
- macOS CI runs an isolated temporary-HOME acceptance through setup, upgrade,
  diagnose, and uninstall.
- Tunnel diagnostics retain the 12 newest redacted failures across app and
  process restarts, and expose the latest one in the menu and all records in
  `macmcp diagnose`.
- The idle CPU issue is resolved in 0.2.24: the pinned MCP Swift SDK's empty
  stdio retry now backs off to 100 ms for both the bridge and EventKit sidecar.
- CheICalMCP now builds only with the reviewed, checksum-verified
  `CheICalMCP.Package.resolved` graph and `--disable-automatic-resolution`.
- Custom plain IMAP requires an explicit `--allow-unsafe-plain-imap` override.
  Local IPC has bounded frames, clients, concurrent requests, and deadlines.
- The mail and EventKit sidecars are embedded only in the signed app bundle.
  The installer no longer stages `libexec` copies.
- Canonical product, package, executable, bundle, state-path, and Keychain
  names now use the `macmcp` namespace. The installer carries legacy aliases
  and state forward during an upgrade.
- The menu-bar runtime holds a per-user exclusive lock. A repeated app launch
  now leaves the existing runtime active, and the restart helper waits for the
  current process to exit instead of starting a second sidecar and tunnel tree.
- A live remote ChatGPT tunnel session completed consecutive Mail calls after
  tunnel reconnect. The app, tunnel client, local proxy, and both mail
  sidecars remained healthy throughout.
- Subsequent signed Cask updates preserved the working ChatGPT tunnel in
  already-open chats; discovery and normal tool calls did not regress after
  updates.
- ChatGPT validation covered both Gmail and iCloud: recipient-free managed
  drafts were created and updated, and disabling Draft creation allowed blocked
  a later update immediately without restarting MacMCP.
- Public sidecar outputs are bounded after JSON escaping and structured-output
  duplication, rather than only at their raw source-text size. This prevents a
  large Calendar, Reminders, mail, or attachment response from producing an
  oversized remote MCP frame.
