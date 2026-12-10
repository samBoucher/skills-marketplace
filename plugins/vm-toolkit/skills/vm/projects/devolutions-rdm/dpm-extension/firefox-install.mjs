// node firefox-install.mjs <bidi ws url> <extension folder in the VM>
// Installs an unpacked build as a temporary add-on in a short WebDriver BiDi session of its own (as
// automation/firefox-mcp-dpm.mjs does for a local Firefox), and prints its ID.
const [endpoint, dir] = process.argv.slice(2);
const ws = new WebSocket(`${endpoint}/session`);
await new Promise((resolve, reject) => {
    ws.onopen = resolve;
    ws.onerror = () => reject(new Error(`could not connect to ${endpoint}`));
});

let id = 0;
const pending = new Map();
ws.onmessage = (message) => {
    const data = JSON.parse(String(message.data));
    pending.get(data.id)?.(data);
    pending.delete(data.id);
};
const send = (method, params) => new Promise((resolve, reject) => {
    const commandId = ++id;
    const timer = setTimeout(() => reject(new Error(`${method} timed out`)), 20_000);
    pending.set(commandId, (data) => {
        clearTimeout(timer);
        data.type === "error" ? reject(new Error(`${method}: ${data.error} ${data.message}`)) : resolve(data.result);
    });
    ws.send(JSON.stringify({id: commandId, method, params}));
});

try {
    await send("session.new", {capabilities: {}});
    const result = await send("webExtension.install", {extensionData: {type: "path", path: dir}});
    console.log(`installed ${result.extension}`);
    await send("session.end", {});
} catch (error) {
    console.error(error.message);
    process.exitCode = 1;
} finally {
    ws.close();
}
