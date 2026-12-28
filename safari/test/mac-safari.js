// Runs the extension's scripts inside real macOS Safari through safaridriver.
const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert");

const root = path.resolve(__dirname, "..", "..");
const source = ["blocker.js", "content.js"].map((file) => fs.readFileSync(path.join(root, "src", file), "utf8")).join("\n");
const driver = "http://localhost:4444";

async function call(method, url, body) {
  const response = await fetch(driver + url, { method, body: body && JSON.stringify(body) });
  const { value } = await response.json();
  if (!response.ok) throw new Error(JSON.stringify(value));
  return value;
}

(async function main() {
  const { sessionId, capabilities } = await call("POST", "/session", { capabilities: { alwaysMatch: { browserName: "safari" } } });
  console.log("Safari", capabilities.browserVersion);
  const session = `/session/${sessionId}`;
  const run = (script) => call("POST", `${session}/execute/sync`, { script, args: [] });
  try {
    for (const [name, inject, expected] of [
      ["desktop", false, "desktop popup present scroll locked"],
      ["desktop", true, "desktop popup removed scroll free"],
      ["mobile", true, "mobile popup removed scroll free"],
      ["unrelated", true, "unrelated popup present scroll locked"]
    ]) {
      await call("POST", `${session}/url`, { url: `http://localhost:18437/${name}` });
      if (inject) await run(source);
      await new Promise((resolve) => setTimeout(resolve, 3500));
      const status = await run("return document.getElementById('status').textContent");
      console.log(inject ? "with extension code:" : "without:", status);
      assert.equal(status, expected);
    }
  } finally {
    await call("DELETE", session);
  }
})();
