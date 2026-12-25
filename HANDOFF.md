# Handoff

Shared note between the agents that work on Nidestream. Read it before you start, update it before you stop.

## Current state

- App 1.0.9 and extension 1.3.1 are released. 1.0.8 and 1.0.9 are 1.0.7 with the privacy fixes described in the log.
- The website's privacy policy describes 1.0.9.
- Branch `thedanielbolu/mercury-package`, not merged: the Mercury design system is a package of its own now, at
  https://github.com/thedanielbolu/Mercury. That repository is private, so only its owner can build the app from there.

## Working on now

Nobody.

## Next up

- Look at the app itself on `thedanielbolu/mercury-package`, then merge it. Before that, decide whether Mercury becomes
  public: this repository is, and can't be built by others without it.
- The owner uploads extension 1.3.1 to the stores: `docs/store/PUBLISHING.md`, "Updating".
- `docs/index.html` says "coming soon" for both stores. Link the Firefox listing once the owner gives its address.
- To decide: keep the "Download video" button off YouTube before the Chrome upload. Google can reject an extension for it.

## Not tested

- Anything on macOS 14 to 26 or on an Intel Mac; only 27.0.1 on Apple silicon was used. If macOS there doesn't refuse
  `co.uk` and `github.io`, cookies go to the exact host only.
- The cookie rules over https in the app itself (only in unit tests), and with a SOCKS proxy.

## Known problems

- Passwords that 1.0.7 and earlier left in the Keychain for dropped duplicates are still there.
- `dropsConnectionsThatDontHelp` in the integration tests depends on timing and fails now and then on a busy Mac:
  5 of 24 runs on main at 5d1f1df, 4 of 24 with the privacy fixes.
- An https playlist that names `http://` addresses on its own site gets no cookies there, also when macOS turns the
  request into https by itself (hosts on its HSTS list, such as all `.dev` names).
- The quality list in New Download is fetched with the system's proxy, not the one set in Settings. So it was in 1.0.7.
- A link that redirects to another website for its login (some archives sign in on a central site) can't be downloaded
  with a username and password. The error says why. Up to 1.0.8 it worked, as the password went to any server that asked.
- If `downloads.json` can't be read, the list is empty and the next change or quit overwrites the file. So it was in 1.0.7.

## Decisions to keep

- `Views/Theme.swift` holds what is Nidestream's own: colours, the lens, and control sizes. Components are changed in
  Mercury, and reach the app with a new version of the package.
- Cookies go only to the website they were read for, meaning the same registrable domain, and never from https to http.
  `CookieScope` decides. Every new request that carries a download's headers should use it, with `RequestDelegate` for
  redirects: URLSession copies a `Cookie` header to wherever a redirect leads.
- A download's login follows the same rule when its address changes. Change addresses with `move(to:)`, not by setting
  `url`, and take the password of a dropped login out of the Keychain.
- A login only answers the website in the download's address, by the rule for cookies, and never a proxy.
  `RequestDelegate.login` decides.
- Change Address can't take a login for the new website. If that site asks for one, it sends the user to New Download,
  which continues the same file with the login entered there.
- macOS's own cookie store answers which suffixes are shared, so the app doesn't carry a list that goes out of date.

## Log

### 2026-12-25, Claude, `thedanielbolu/mercury-package`

- Took `Views/Mercury.swift` out. The app uses the Mercury package instead, with its own look in `Views/Theme.swift`.
- `scripts/test.sh` stopped before running anything where Xcode is installed. Fixed.
- `BrowserExtension/popup.css` keeps its own copy of Mercury's web tokens, as an extension can't load a package.
- Checked: `scripts/test.sh` passes (66 tests). A release build for Apple silicon and Intel works. All `--render-ui` pictures
  were compared with those of 1.0.9: they differ no more than two runs of 1.0.9 do.
- Not checked: the app on screen, so neither Liquid Glass nor anything that moves. `scripts/build-app.sh` wasn't run.
- Left: the items under Next up and Known problems.

### 2026-12-20, Claude, released from `main`

- Released 1.0.9 with the two entries below. Pushing `main` publishes `docs/`, so the policy went online with the app.
- Added a test that logins still reach every kind of host: with a port, IPv4, IPv6, one-word and accented names.
- Checked: `scripts/test.sh` passes (66 tests). Logins over https, against a local server with a throwaway certificate.
- Not checked: any real website, and an Intel Mac or macOS before 27.
- Left: the items under Next up and Known problems.

### 2026-12-20, Claude, `thedanielbolu/determined-blackwell-764c42`, after the entry below

- A download's login is no longer offered to another website that a redirect leads to, or over http when the address is
  https. Nor to a proxy that asks for one. This goes for link checks and downloads; streams never used a login.
- When such a website asks for a login, the error names it instead of only saying HTTP 401.
- Updated `docs/privacy.html`.
- Checked: `scripts/test.sh` passes (65 tests, 4 of them new; the one for a redirect to another site fails with the fix
  taken out). The same copy of the app as below: its 50 checks still pass, and so do 10 new ones for redirects, of which 5
  fail on the commit before.
- Not checked: a real proxy that asks for a login (only the rule itself, in a unit test), and any real website.
- Left: the items under Next up and Known problems.

### 2026-12-20, Claude, `thedanielbolu/determined-blackwell-764c42`, on top of 1.0.8

- Cookies and login no longer go along when a download's address changes to another website, or from https to http: Change
  Address, editing the address in New Download, and continuing an older download with a new link. The password leaves the
  Keychain. If Change Address is refused, the download keeps both.
- Change Address also sent a website login from Settings for the old site to the new one. It no longer does.
- In New Download, a login typed for one website isn't used to check an address on another. It stays in the window, and is
  used for the address shown once the user presses Download or Continue.
- Updated `docs/privacy.html`.
- Checked: `scripts/test.sh` passes (61 tests, 3 of them new; the ones for other sites fail with the fix taken out). Also
  a copy of the app with its own list, settings and Keychain, against a local server standing in for several sites, with
  the real New Download window: all 50 checks pass, and 18 of them fail on 1.0.8. These scripts aren't in the repository.
- Not checked: the Change Address window itself (only what it calls), and any real website.
- Left: the items under Next up and Known problems.

### 2026-12-20, Claude, released from `main`

- Released 1.0.8 with the privacy fixes of the entry below, and three more found in review:
  - A server name longer than DNS allows no longer keeps `CookieScope` busy for seconds.
  - A login changed while a link is checked moves along whole, not the old user name with the new password.
  - Continue on a download that was removed meanwhile starts it as a new one. Before, it only left the password in the
    Keychain.
- `scripts/test.sh` picks a free port now. On the fixed one it once reached another program's server.
- Checked: `scripts/test.sh` passes (58 tests). A copy of the app with its own list, port and Keychain entries, against a
  local server standing in for several sites (30 checks): redirects, an encrypted stream from three sites, duplicates
  with a login, the launch clean-up, the quality list, and a login typed in New Download and passed on with Continue. The
  last two fixes fail those checks without the change. These scripts aren't in the repository.
- Left: the items under Next up and Known problems.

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
