# Store listing: Nidestream Integration

Copy these into the Chrome Web Store dashboard and the Firefox Add-ons (AMO) submission form.
Packages come from `scripts/package-extensions.sh` (`build/extensions/*.zip`).

## Name

Nidestream Integration

(The manifest name. Searching "Nidestream" finds it in both stores.)

## Summary (132 characters max)

Send downloads, links and videos to the Nidestream download manager for macOS.

## Category

- Chrome Web Store: **Productivity → Tools** (or **Workflow & Planning**)
- Firefox Add-ons: **Download Management**

## Description

Nidestream Integration connects your browser to Nidestream, a free download manager for macOS that
makes downloads faster, resumes them after interruptions, and picks up expired links where they left
off.

With the extension and the Nidestream app installed:

• Downloads you start in the browser go to Nidestream automatically (you choose which file types).
• Right-click any link and choose "Download with Nidestream".
• "Download all links" and "Download selected links" collect every file on a page so you can pick
  which ones to get.
• Videos and audio a page plays are detected, and a "Download video" button appears over large videos.
  Streaming videos (HLS) are saved as a single file.
• Downloads keep your login: the extension passes the cookies for the file's address to Nidestream, so
  files behind a sign-in still download.

Nidestream then downloads each file over several connections at once, pauses and resumes, keeps a
queue, schedules downloads and limits speed when you ask it to.

REQUIRES THE NIDESTREAM APP FOR macOS. Open it once after installing; from then on the extension
starts it whenever a download begins and it isn't running. Without the app, the browser downloads
files as usual. Get the app at: https://thedanielbolu.github.io/Nidestream/

Privacy: for a download, the extension passes the file's address, the address and title of the page, and
the cookies for that file's site to the Nidestream app on your own Mac (at 127.0.0.1). The app uses them
only to find and download your files. The extension sends nothing to the developer or anyone else, and
has no analytics. Privacy policy: https://thedanielbolu.github.io/Nidestream/privacy.html

## Single purpose (Chrome Web Store, Privacy tab)

Hand downloads, links and media from the browser to the Nidestream download manager app installed on
the same Mac, so Nidestream can download them.

## Permission justifications (Chrome Web Store, Privacy tab)

| Permission | Justification |
| --- | --- |
| `downloads` | To notice when the user starts a download, cancel it in the browser and hand the same file to the Nidestream app instead, which is the extension's purpose. If the app can't be reached or started, the download is left to the browser. |
| `nativeMessaging` | Starts the Nidestream app on the user's Mac when a download begins and the app isn't running, so downloads are still handed over. The app registers itself for this when it runs; the only message sent is a request to start, and the reply only says whether the app started. No data from the browser goes through it. |
| `contextMenus` | Adds "Download with Nidestream", "Download selected links with Nidestream", "Download all links with Nidestream" and "Download media with Nidestream" to the right-click menu. |
| `webRequest` | Reads the content type and size of responses (never their contents) to recognise video and audio files and streaming playlists a page loads, so the user can download them. Nothing is blocked or modified. |
| `cookies` | Reads the cookies for a file's address when the user downloads it and, when the user asks for a list of links or videos to pick from, those of the sites they are on (25 at most). It passes them only to the Nidestream app on the same Mac, which sends them with its requests for the file, so files behind a sign-in still download. They are never sent to the developer or used for anything else. |
| `storage` | Remembers the user's "Take over downloads" switch, the file types the app takes over (so downloads can be judged while the app is closed) and the media found on open tabs. |
| `scripting` | When the user chooses "Download all links" or "Download selected links", reads the addresses and text of the links, images and media on that page so the user can pick which files to download. Runs only on that user action. |
| Host permission `<all_urls>` | Downloads and videos can come from any website, so the extension needs to see download links, media responses and cookies on whatever site the user downloads from. It acts only on downloads, on media the page loads, and on the user's menu choices. |
| Content script on all pages | Shows the "Download video" button when the pointer is over a large video, and short status messages. It reads nothing from the page except the video's address and the page's title, when the user clicks the button. |

**Remote code:** No. All code is in the package.

## Data usage (Chrome Web Store, Privacy tab)

The extension does not collect user data: it passes what it handles only to the Nidestream app on the
user's Mac, and nothing goes to the developer. Download addresses, page addresses, page titles and the
cookies needed for a download are passed to the app over 127.0.0.1, and used only to find and download
files.

Tick **Authentication information** (the cookies a download needs), **Web history** (the addresses and
titles of pages downloads come from) and **Website content** (the links, images and media read from a page
for "Download all links"). Strictly, the extension sends none of it off the Mac (the app sends the cookies, page address
and user agent only with its requests for the file), but declaring it matches the permissions a reviewer sees, and
Chrome's rules count data handled on the device. Leave the other types unticked, then tick all
three certifications: Nidestream doesn't sell user data, doesn't use it beyond downloading, and doesn't use
it for credit decisions.

## What's new

Firefox Add-ons has a **Release notes** box for each version. The Chrome Web Store has none.

1.3.1:

> • The popup, the "Download video" button and the messages have a new dark look that matches Nidestream 1.0.7.
> • Firefox 153 and later: on sites with strict security rules, the "Download video" button now looks right and sits on
>   the video.
> • Firefox now lists the data the extension passes to the Nidestream app on your Mac. What it passes hasn't changed.

1.3.0, if the store doesn't have it yet (it asks for one new permission, `nativeMessaging`):

> • Downloads are taken over even when Nidestream is closed: the extension starts it.

## Firefox: data collection

The Firefox package declares `"data_collection_permissions": { "required": ["browsingActivity", "websiteContent"] }`
since 1.3.1; before that it said `none`. Nothing goes to the developer or third parties, but Mozilla's
[add-on policies](https://extensionworkshop.com/documentation/publish/add-on-policies/) count everything that leaves the
browser, also for an app on the same Mac: page addresses (browsing activity), and links, page titles and cookies (website
content). Firefox shows these two when the extension is installed, and to people who have it when it updates. In the AMO
reviewer notes, add:

> The extension only communicates with a companion macOS app on the same computer at
> http://127.0.0.1:51515. To test it, install Nidestream from https://thedanielbolu.github.io/Nidestream/, open it, then
> start any download (for example a .zip file) in Firefox: Nidestream takes it over. Quit Nidestream
> and start another: the extension starts the app through native messaging (the app registers the
> host app.nidestream.host when it runs) and hands it the download.
> The app isn't notarized yet: after the first launch is blocked, open System Settings → Privacy &
> Security and click "Open Anyway".
> Version 1.3.1 changes how the popup and the in-page button look (content.js, popup.html, popup.css, popup.js).
> background.js is the same as in 1.3.0 and there are no new API permissions. The manifest now declares the data passed to
> the companion app, where it said "none" before. What is passed has not changed.

## Support

- Homepage URL: https://thedanielbolu.github.io/Nidestream/
- Support URL: https://github.com/thedanielbolu/Nidestream/issues
- Privacy policy URL: https://thedanielbolu.github.io/Nidestream/privacy.html
