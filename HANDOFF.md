# Handoff

Shared note between the agents that work on Nidestream. Read it before you start, update it before you stop.

## Current state

- App 1.0.7 and extension 1.3.1 are released.
- Branch `thedanielbolu/determined-blackwell-764c42` holds three privacy fixes for the next version. It isn't merged,
  pushed or released.

## Working on now

Nobody.

## Next up

- Merge the privacy fixes, then release them. `docs/privacy.html` on that branch describes the new behaviour, so
  publish it together with the app version that has the fixes.

## Not tested

- The cookie and login fixes in the app itself with a real website.
- The New Download window's part: the quality list, and Continue passing on a typed login. It was only compiled.
- The shared-suffix check on macOS 14 to 26 (tried on 27.0.1). If macOS doesn't refuse `co.uk` and `github.io`,
  cookies go to the exact host only.

## Known problems

- When the user changes a download's address to another website, its old cookies and login stay with it and go to the
  new one: Change Address, editing the address in New Download, and continuing with a new link that has no cookies.
- Passwords that 1.0.7 and earlier left in the Keychain for dropped duplicates are still there.
- `dropsConnectionsThatDontHelp` in the integration tests depends on timing and fails now and then on a busy Mac:
  5 of 24 runs on main at 5d1f1df, 4 of 24 with the privacy fixes.

## Decisions to keep

- Cookies go only to the website they were read for, meaning the same registrable domain, and never from https to http.
  `CookieScope` decides. Every new request that carries a download's headers should use it, with `RequestDelegate` for
  redirects: URLSession copies a `Cookie` header to wherever a redirect leads.
- macOS's own cookie store answers which suffixes are shared, so the app doesn't carry a list that goes out of date.

## Log

### 2026-12-20, Claude, `thedanielbolu/determined-blackwell-764c42`

- Streams, link checks and file downloads no longer send cookies to another website that a playlist or redirect names.
- A download found finished at launch loses its cookies, in the saved list too. So do finished ones that 1.0.7 left with them.
- A new download that turns out to be a duplicate no longer leaves its password in the Keychain. If an older download
  continues with the new link, it takes over the login.
- Updated `docs/privacy.html`.
- Checked: `scripts/test.sh` passes (57 tests, 9 of them new). An earlier run failed only on the timing test under Known
  problems. The new tests fail with the fixes taken out. The launch and Keychain fixes were also run in the real
  `DownloadManager` with a stand-in Keychain and list, on the old code (bugs seen) and the new (gone). That check isn't
  in the repository, because the test target can't reach the app's code.
- Left: the items under Next up and Known problems.
