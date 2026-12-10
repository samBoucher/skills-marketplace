# Safari automation of the DPM extension, in the macOS VM

The DPM automation scripts (`DPMBrowserExtension/automation`) drive the extension in the VM's Safari with
`DPM_BROWSER=safari`, as they do Chrome (CDP) and Firefox (BiDi). Safari is the most limited of the three: read
**Limits** before planning a test on it. Setup of the VM and of `dpm-vm`: [../README.md](../README.md).

## Start

```bash
dpm-vm up                                   # the macOS VM (once)
DPM_SAFARI_DIR=<worktree>/DPMBrowserExtension/dist/safari dpm-vm safari [<url>]
```

`dpm-vm safari`:

1. Wraps the Safari build (`pnpm safari-vite`, default `dist/safari` beside the Chrome build) in the signed
   `DPM Safari Dev.app` (`build-safari-app.sh`), copies it to the VM and runs it once, which registers the extension.
   **First time in a VM**: it opens Safari > Settings > Extensions; enable "DPM Safari Dev" and "Always Allow on Every
   Website" by VNC clicks, then run `dpm-vm safari` again. Enabled stays enabled across rebuilds and restarts.
2. Turns on remote automation (`sudo safaridriver --enable`) and quits Safari.
3. Starts `safaridriver -p 4444` in the VM as the remote command of an SSH tunnel, Mac `127.0.0.1:14444` → VM `4444`
   (`$STATE/sf-tunnel.pid`, shown by `dpm-vm status` as `sf-tunnel`). The driver lives as long as the tunnel.
4. Runs `safari-session.mjs`: finds the extension's address and opens the WebDriver session the scripts share (below).
   It writes `$TMPDIR/dpm-vm-safari.json` on the Mac: `{driverUrl, sessionId, extensionBase}`.
5. Opens a normal Safari window on `<url>` beside the automation window, for real clicks.

Run it again after each rebuild of the extension, and whenever Safari was quit or restarted. `dpm-vm down` removes the
state file.

## Scripts

From `DPMBrowserExtension` (`--vm` is accepted and changes nothing: Safari always means the VM's):

| Command | What |
|---|---|
| `pnpm automation:safari dvls` (`cloud1`, `cloud2`) | the workspace setups (`cloud1` not tried yet) |
| `pnpm automation:safari:vault-filter dvls --all` | vault filter |
| `pnpm automation:safari:popup open\|read\|click "<text>"\|click x,y\|type "<text>"\|close` | the real toolbar popup; no `--shot` |
| `pnpm automation:safari:sf tabs\|click x y\|key <name>\|type <text>\|wheel x y dy\|requests start\|read\|clear` | `ff.ts` on Safari; no `reload` (run `dpm-vm safari` again) |
| `pnpm automation:safari:type-credential ...` | as for the other browsers (not tried on Safari yet) |

There is no MCP for Safari: Apple's `safaridriver --mcp` cannot open extension pages, and Safari allows one WebDriver
session, which the scripts hold. Look at the screen with the vm-toolkit (`vm_screenshot dpm`); click in the **normal**
window with `vm_click`.

## How it works

- **WebDriver Classic, under the BiDi layer.** `automation/lib/webdriver/classic.ts` (`ClassicConnection`) answers the
  BiDi commands `automation/lib/bidi/page.ts` sends (the Firefox layer), with Classic HTTP calls. Safari's own BiDi
  (`safari:experimentalWebSocketUrl`) lacks input, screenshots, network, cookies and events, so it is used only to find
  the extension's address. A poller lists the window handles each second to report new and closed tabs, and the
  current tab's address is read again after each script and action and on each poll: Classic tells nothing of a page
  that navigates by itself (a form submitted, a redirect).
- **One session for every script.** The session and its automation window outlive a script; `automation/lib/safari.ts`
  attaches to it from the state file, one script at a time (lock `$TMPDIR/dpm-vm-safari-script.pid`), and saves the
  tabs' addresses, the helper tab and the last web tab for the next script. When the session ended (someone clicked
  "Stop Session") while Safari kept running, the next script opens a new one: same extension address, same storage.
- **The extension's address** (`safari-web-extension://<UUID>/`) is random per Safari launch, and `State.plist`'s
  `LastSeenBaseURL` lags. `safari-session.mjs` opens a test page (authenticationtest.com) in a BiDi session, clicks the
  extension's icon in a field, and reads the in-page UI's iframe address from `browsingContext.getTree`.
- **Helper tab.** Classic reaches only tabs. A tab on the extension's web-accessible `content-script/assets/assets/blank.html`
  has the extension's full API (`tabs`, `storage`, `cookies`, `webRequest`, `runtime.getBackgroundPage`,
  `extension.getViews`, `browserAction.openPopup`): it stands in for the service worker (`getExtensionWorker`), as in
  Firefox, and reads/clears cookies (Classic sees only the current page's).
- **Extension pages.** A tab must have navigated once (to `about:blank`) before it may open `blank.html`; then
  `popup/index.html` and other pages that are not web-accessible are reached from `blank.html` by setting
  `location.href` (`page.ts` `gotoSafariExtensionPage`). Safari gives a tab a new window handle when it turns into an
  extension page or back; `ClassicConnection` keeps the tab's first handle as its id.
- **Toolbar popup.** From the helper: activate the web tab (`tabs.update`), then `browserAction.openPopup()` (no user
  gesture needed), each step in its own evaluation; commands then run in `extension.getViews({type: "popup"})[0]`.

## Limits

- **The automation window takes no real input.** A VNC click in it shows "This Safari window is remotely controlled"
  (Continue Session / Stop Session / Turn Off All Automation). Click in the normal window instead: same extension, same
  storage. Scripted clicks (`sf click`) in the automation window are real pointer events (`isTrusted: true`).
- **Working in a tab brings it to the front.** Every command switches WebDriver to its tab, and in Safari that shows
  the tab; a switch also closes an open toolbar popup. The popup code reactivates the web tab before opening; `sf`
  acts on the last web tab a script worked in; `sf tabs` shows no titles (reading them would cycle the tabs).
- **No screenshots of the popup or the in-page UI from WebDriver** (`--shot` refused): use `vm_screenshot`.
- **A Safari restart** gives the extension a new address and **empties its storage** (sign-ins, settings): run
  `dpm-vm safari`, then the setups again.
- **One WebDriver session per Safari**: no MCP beside the scripts, and one script at a time.
- **No extension reload**: rebuild, then `dpm-vm safari` (it rebuilds the app and restarts Safari, so storage is lost).
- No network log of pages (only the extension's own requests, through `sf requests`), no console log.

## Troubleshooting

- **"session not created … timed out while connecting to a Safari instance"**: a Safari that safaridriver did not
  launch (opened with `open`, or by the dev app) never accepts a session. `dpm-vm safari` quits Safari before the
  session for this reason; if it still happens, `dpm-vm ssh 'pkill -x Safari'` and run it again. An open Safari >
  Settings window can also block it. After a macOS upgrade, remote automation may be off again (`dpm-vm safari` runs
  `safaridriver --enable` each time).
- **safaridriver started from SSH dies with the SSH session**, even with `nohup`; started through `launchctl submit` it
  stays up but cannot reach Safari. Hence the tunnel's remote command. Its `-b/--bidi` port never opens.
- **"the extension's in-page UI did not open on the test page"**: the extension is not enabled, or not allowed on every
  website (step 1), or the test page did not load (VM proxy: `dpm-vm status`).
- **"The Safari session ended … run dpm-vm safari again"** / "is dpm-vm safari running, with its tunnel?": Safari or the
  tunnel is gone; run `dpm-vm safari`.
- **First DVLS connection test after a launch failed once** ("failed the connection test, nothing was saved"); the same
  click a second later passed. Run the setup again.
- Do not run developer tools (`strings`, `otool`…) in the guest: they pop the Command Line Tools install dialog.
