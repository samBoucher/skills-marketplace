// dpm-vm safari, last step: opens the WebDriver session the DPM automation scripts share, and finds the extension's
// address, which Safari picks anew at each launch (safari-web-extension://<UUID>/; State.plist's LastSeenBaseURL lags).
//
//   node safari-session.mjs <driver url> <state file> <ssh host> <start url>     (SSH_OPTS in the environment)
//
// The address only shows as an iframe of the extension's in-page UI, and only Safari's experimental BiDi lists frames:
// a first session with BiDi opens a test page, clicks the extension's icon in a field, and reads the iframe's address
// from browsingContext.getTree. That session ends, and a plain Classic one (the scripts' WebDriver layer) replaces it.
// The state file then holds {driverUrl, sessionId, extensionBase}; automation/lib/safari.ts reads and updates it.
import {spawn} from "node:child_process";
import {existsSync, readFileSync, writeFileSync} from "node:fs";
import net from "node:net";

const [driverUrl, stateFile, sshHost, startUrl = "about:blank"] = process.argv.slice(2);
const testPage = "https://authenticationtest.com/simpleFormAuth/";
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

if (!driverUrl || !stateFile || !sshHost) {
    console.error("usage: node safari-session.mjs <driver url> <state file> <ssh host> [<start url>]");
    process.exit(2);
}

async function wd(method, path, body) {
    const response = await fetch(driverUrl + path, {
        method,
        headers: {"Content-Type": "application/json"},
        body: method === "GET" || method === "DELETE" ? undefined : JSON.stringify(body ?? {}),
        signal: AbortSignal.timeout(90_000)
    });
    const {value} = await response.json();

    if (value?.error) {
        throw new Error(`${method} ${path}: ${value.error}: ${value.message}`);
    }

    return value;
}

// "none": commands return without waiting for page loads; the scripts wait themselves.
function newSession(capabilities) {
    return wd("POST", "/session", {capabilities: {alwaysMatch: {browserName: "safari", pageLoadStrategy: "none", ...capabilities}}});
}

async function waitComplete(sid) {
    for (const deadline = Date.now() + 30_000; Date.now() < deadline; await sleep(500)) {
        const state = await wd("POST", `/session/${sid}/execute/sync`, {script: "return document.readyState", args: []}).catch(() => undefined);

        if (state === "complete") {
            return;
        }
    }

    throw new Error("the page did not load in 30 s");
}

function freePort() {
    return new Promise((resolve, reject) => {
        const server = net.createServer();

        server.once("error", reject);
        server.listen(0, "127.0.0.1", () => {
            const {port} = server.address();
            server.close(() => resolve(port));
        });
    });
}

/** The extension's base address, read from the frames of the test page once its in-page UI opened. */
async function discoverExtensionBase() {
    const session = await newSession({webSocketUrl: true, "safari:experimentalWebSocketUrl": true});
    const sid = session.sessionId;
    let ws;
    let tunnel;

    try {
        if (!session.capabilities?.webSocketUrl) {
            throw new Error("Safari gave no BiDi address (safari:experimentalWebSocketUrl)");
        }

        const wsUrl = new URL(session.capabilities.webSocketUrl);
        // Safari gives each session's BiDi server a random port in the VM: tunnel it for this step only.
        const localPort = await freePort();
        tunnel = spawn("ssh", [...(process.env.SSH_OPTS ?? "").split(/\s+/).filter(Boolean), "-N", "-o", "ExitOnForwardFailure=yes",
            "-L", `${localPort}:127.0.0.1:${wsUrl.port}`, `admin@${sshHost}`], {stdio: "ignore"});
        await sleep(1500);
        wsUrl.host = `127.0.0.1:${localPort}`;
        ws = new WebSocket(wsUrl.href);
        await new Promise((resolve, reject) => {
            ws.onopen = resolve;
            ws.onerror = () => reject(new Error(`could not reach Safari's BiDi server through the tunnel (${wsUrl.href})`));
        });

        let nextId = 1;
        const pending = new Map();
        ws.onmessage = (message) => {
            const data = JSON.parse(message.data);
            pending.get(data.id)?.(data);
            pending.delete(data.id);
        };
        const bidi = (method, params = {}) => new Promise((resolve) => {
            const id = nextId++;
            pending.set(id, resolve);
            ws.send(JSON.stringify({id, method, params}));
            setTimeout(() => pending.delete(id) && resolve({error: "timeout"}), 15_000);
        });

        await wd("POST", `/session/${sid}/url`, {url: testPage});
        await waitComplete(sid);

        for (let attempt = 0; attempt < 5; attempt++) {
            // The content script adds its icon at the right end of the field after the page loaded.
            await sleep(attempt === 0 ? 2000 : 1500);
            const box = await wd("POST", `/session/${sid}/execute/sync`, {
                script: "const field = [...document.querySelectorAll('input')].find((i) => !['hidden', 'checkbox', 'radio', 'submit'].includes(i.type) && i.offsetParent);"
                    + " if (!field) return null; field.scrollIntoView({block: 'center'}); const b = field.getBoundingClientRect(); return [b.right, b.top, b.height];",
                args: []
            });
            if (!box) {
                continue;
            }

            const [right, top, height] = box;

            await wd("POST", `/session/${sid}/actions`, {actions: [{type: "pointer", id: "mouse", parameters: {pointerType: "mouse"}, actions: [
                {type: "pointerMove", x: Math.round(right - 16), y: Math.round(top + height / 2)},
                {type: "pointerDown", button: 0},
                {type: "pointerUp", button: 0}
            ]}]});
            await wd("DELETE", `/session/${sid}/actions`).catch(() => undefined);
            await sleep(2000);

            const tree = await bidi("browsingContext.getTree", {});
            const urls = [];
            const walk = (contexts) => contexts?.forEach((context) => {
                urls.push(context.url);
                walk(context.children);
            });
            walk(tree.result?.contexts);

            // Another enabled Safari extension (DPM's store build, say) could show a frame too: refuse to guess.
            const bases = [...new Set(urls.filter((url) => url.startsWith("safari-web-extension://")).map((url) => new URL("/", url).href))];

            if (bases.length > 1) {
                throw new Error(`several extensions show a frame on the test page (${bases.join(", ")}): disable the others in Safari > Settings > Extensions`);
            }

            if (bases.length === 1) {
                return bases[0];
            }
        }

        throw new Error("the extension's in-page UI did not open on the test page: is the extension enabled, and allowed on every website?");
    } finally {
        ws?.close();
        tunnel?.kill();
        // Safari takes one session at a time.
        await wd("DELETE", `/session/${sid}`).catch(() => undefined);
    }
}

if (existsSync(stateFile)) {
    const {sessionId} = JSON.parse(readFileSync(stateFile, "utf8"));

    // A session left from before (Safari was restarted, so it is gone; end it anyway when Safari kept running).
    await wd("DELETE", `/session/${sessionId}`).catch(() => undefined);
}

try {
    const extensionBase = await discoverExtensionBase();
    const {sessionId} = await newSession({});

    // A new tab navigates once before it may open an extension page (lib/bidi/page.ts); start on the start page.
    await wd("POST", `/session/${sessionId}/url`, {url: startUrl});
    writeFileSync(stateFile, `${JSON.stringify({driverUrl, sessionId, extensionBase}, null, 2)}\n`);
    console.log(`session ${sessionId}, extension ${extensionBase}`);
} catch (error) {
    console.error(`safari-session: ${error.message}`);
    process.exit(1);
}
