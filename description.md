Loading more items can loop forever

The person agreed with the advice: Fix it so loading stops when no items fit.

A Finding of the review after main of r3#01.

Severity: low
Place: Sources/MacMCPBridge/JSONResponseCompactor.swift:221

trimLargestList searches down to kept = 0. If only 0 items fit (for example under a very tight budget or with oversized non-string metadata), trimmedObject sets has_more = true and next_offset = offset + 0, instructing the caller to retry the exact same offset indefinitely.

## Mail search tests couldn't run

The person agreed with the advice: Run the tests on a computer with Xcode installed.

A Finding of the review after main of r3#01.

Severity: medium

criterion 3 is not decided: MailSearchResponseJSONTests.swift is present and matches package types, but swift test cannot run here because only Command Line Tools are installed (no module 'XCTest').

## Opening emails after a 25-result search remains untested

The person agreed with the advice: Test whether ChatGPT can open an email after finding 25 results.

A Finding of the review after main of r3#01.

Severity: medium

criterion 5 is not decided: Protected identifier keys preserve message_id handles and mail.read stays valid JSON, but 25-message search followed by mail.read within ChatGPT's tool-call limit was not verified live through the tunnel.