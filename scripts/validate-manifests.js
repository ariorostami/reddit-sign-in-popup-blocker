const fs = require("node:fs");
const path = require("node:path");

const root = path.resolve(__dirname, "..");
const manifests = [
  path.join(root, "manifests", "chrome.json"),
  path.join(root, "manifests", "firefox.json"),
  path.join(root, "manifests", "safari.json")
];

function assert(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}

for (const manifestPath of manifests) {
  const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
  const name = path.basename(manifestPath);

  assert(manifest.manifest_version === 3, `${name}: expected Manifest V3`);
  assert(manifest.version === "1.3.1", `${name}: expected version 1.3.1`);

  if (name === "firefox.json") {
    assert(
      manifest.browser_specific_settings.gecko.data_collection_permissions.required.includes("none"),
      `${name}: expected no-data-collection declaration`
    );
    assert(manifest.browser_specific_settings.gecko_android, `${name}: expected Android compatibility`);
  }
  if (name === "safari.json") {
    assert(manifest.browser_specific_settings.safari.strict_min_version === "15.4", `${name}: Manifest V3 needs Safari 15.4`);
    assert(manifest.icons["1024"], `${name}: missing 1024px icon`);
  }
  assert(!manifest.permissions, `${name}: should not request extension API permissions`);
  assert(!manifest.host_permissions, `${name}: should not request separate host_permissions`);
  assert(Array.isArray(manifest.content_scripts), `${name}: expected content_scripts`);

  const script = manifest.content_scripts[0];
  assert(script.run_at === "document_start", `${name}: content script should run at document_start`);
  assert(script.matches.includes("https://www.reddit.com/*"), `${name}: missing www.reddit.com match`);
  assert(script.matches.includes("https://reddit.com/*"), `${name}: missing reddit.com match`);
  assert(script.js.includes("src/blocker.js"), `${name}: missing shared blocker source`);
  assert(script.js.includes("src/content.js"), `${name}: missing content entrypoint`);
  assert(script.css.includes("src/content.css"), `${name}: missing anti-flash CSS`);

  for (const iconPath of Object.values(manifest.icons)) {
    const source = name === "safari.json" ? iconPath.replace("/icons/", "/safari-icons/") : iconPath;
    assert(fs.existsSync(path.join(root, source)), `${name}: missing icon ${source}`);
    if (name === "safari.json") {
      assert(fs.readFileSync(path.join(root, source))[25] === 2, `${name}: ${source} must not have an alpha channel`);
    }
  }
}

console.log("Manifest validation passed.");
