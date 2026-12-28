// Local stand-in for reddit.com using the popup markup the extension targets.
// HTTPS on 443 (mapped to www.reddit.com in /etc/hosts) for the simulator,
// HTTP on 8080 for safaridriver. Real Reddit is never contacted.
const fs = require("node:fs");
const http = require("node:http");
const https = require("node:https");

const cases = {
  desktop: `<div id="desktop-dynamic-upsell-dialog" class="popup" aria-modal="true">Sign in to continue</div>`,
  mobile: `<configured-xpromo-modal data-xpromo-view-san="xpromo|view|page_fade_blocking">
      <rpl-bottom-sheet dialog-id="sheet" open></rpl-bottom-sheet></configured-xpromo-modal>
    <div id="sheet" class="rpl-bottom-sheet popup">Sign in to continue</div>`,
  unrelated: `<div id="other" class="popup" aria-modal="true">Unrelated dialog</div>`
};

function page(name) {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Fixture ${name}</title>
<style>body{font:18px -apple-system;margin:20px}.rpl-scroll-lock{overflow:hidden}
.popup{position:fixed;inset:35% 8% auto;padding:60px 20px;background:#fff;border:2px solid #888}</style></head>
<body><h1>Public post</h1><p id="status">status pending</p><div style="height:3000px">Comments</div>
<script>
setTimeout(function () { // Reddit inserts the popup after load.
  document.body.classList.add("rpl-scroll-lock");
  document.body.insertAdjacentHTML("beforeend", ${JSON.stringify(cases[name])});
}, 700);
setTimeout(function () {
  const popup = document.querySelector(".popup, configured-xpromo-modal") ? "present" : "removed";
  const scroll = getComputedStyle(document.body).overflow === "hidden" ? "locked" : "free";
  const result = "${name} popup " + popup + " scroll " + scroll;
  document.getElementById("status").textContent = result;
  // The extension's stylesheet hides this element, so it shows whether Safari loaded the extension at all.
  const probe = document.body.appendChild(document.createElement("desktop-dynamic-upsell-modal"));
  const loaded = getComputedStyle(probe).display === "none" ? "yes" : "no";
  probe.remove();
  fetch("/result?" + encodeURIComponent(result) + "&" + loaded);
  if (popup === "present") { // Tell "slow to start" apart from "never ran".
    const started = performance.now();
    const timer = setInterval(function () {
      if (document.querySelector(".popup, configured-xpromo-modal")) return;
      clearInterval(timer);
      fetch("/late?" + Math.round(2500 + performance.now() - started));
    }, 100);
  }
}, 2500);
</script></body></html>`;
}

function handler(request, response) {
  const name = request.url.split("/")[1].split("?")[0];
  if (name === "result") {
    const [result, loaded] = request.url.split("?")[1].split("&");
    console.log("LOADED", loaded);
    console.log("RESULT", decodeURIComponent(result));
  }
  if (name === "late") console.log("LATE popup removed after ms", request.url.split("?")[1]);
  response.writeHead(cases[name] ? 200 : 404, { "content-type": "text/html", "cache-control": "no-store" });
  response.end(cases[name] ? page(name) : "not found");
}

http.createServer(handler).listen(8080);
if (process.argv[2]) {
  https.createServer({ key: fs.readFileSync(`${process.argv[2]}/key.pem`), cert: fs.readFileSync(`${process.argv[2]}/cert.pem`) }, handler).listen(443);
}
