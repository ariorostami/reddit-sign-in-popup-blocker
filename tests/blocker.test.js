import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import { JSDOM } from "jsdom";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const blocker = require("../src/blocker");

let dom;

function setup(html) {
  dom = new JSDOM(html, { url: "https://www.reddit.com/r/test/" });
  dom.window.requestAnimationFrame = function requestAnimationFrame(callback) {
    return dom.window.setTimeout(callback, 0);
  };
  dom.window.cancelAnimationFrame = dom.window.clearTimeout.bind(dom.window);
  return dom.window.document;
}

function waitForObserver() {
  return new Promise(function wait(resolve) {
    dom.window.setTimeout(resolve, 10);
  });
}

beforeEach(function resetDom() {
  vi.useRealTimers();
});

afterEach(function cleanupDom() {
  if (dom) {
    dom.window.close();
    dom = undefined;
  }
});

describe("Reddit logged-out upsell blocker", function suite() {
  it("removes the blocker and restores body scrolling", function test() {
    const doc = setup("<body class=\"rpl-scroll-lock\"><div id=\"desktop-dynamic-upsell-dialog\"></div></body>");

    const result = blocker.cleanup(doc);

    expect(result.removed).toBe(1);
    expect(doc.querySelector("#desktop-dynamic-upsell-dialog")).toBeNull();
    expect(doc.body.classList.contains("rpl-scroll-lock")).toBe(false);
  });

  it("leaves a normal page unchanged", function test() {
    const doc = setup("<body><main><button>Log in</button><p>Public post</p></main></body>");
    const before = doc.body.innerHTML;

    const result = blocker.cleanup(doc);

    expect(result.removed).toBe(0);
    expect(doc.body.innerHTML).toBe(before);
  });

  it("removes a blocker inserted later", async function test() {
    const doc = setup("<body><main>Public post</main></body>");
    const installed = blocker.install(dom.window);

    const modal = doc.createElement("div");
    modal.id = "desktop-dynamic-upsell-dialog";
    doc.body.classList.add("rpl-scroll-lock");
    doc.body.appendChild(modal);

    await waitForObserver();

    expect(doc.querySelector("#desktop-dynamic-upsell-dialog")).toBeNull();
    expect(doc.body.classList.contains("rpl-scroll-lock")).toBe(false);
    installed.disconnect();
  });

  it("handles duplicate blocker inserts without errors", async function test() {
    const doc = setup("<body><main>Public post</main></body>");
    const installed = blocker.install(dom.window);

    for (let index = 0; index < 3; index += 1) {
      const modal = doc.createElement("desktop-dynamic-upsell-modal");
      doc.body.appendChild(modal);
    }

    await waitForObserver();

    expect(doc.querySelectorAll("desktop-dynamic-upsell-modal")).toHaveLength(0);
    installed.disconnect();
  });

  it("does not remove unrelated Reddit modals", function test() {
    const doc = setup("<body><div id=\"unrelated-modal\" role=\"dialog\"><button>Log in</button></div></body>");

    const result = blocker.cleanup(doc);

    expect(result.removed).toBe(0);
    expect(doc.querySelector("#unrelated-modal")).not.toBeNull();
  });

  it("continues working after simulated client-side navigation", async function test() {
    const doc = setup("<body><main>First route</main></body>");
    const installed = blocker.install(dom.window);

    dom.window.history.pushState({}, "", "/r/test/comments/abc/");
    dom.window.dispatchEvent(new dom.window.Event("locationchange"));

    const modal = doc.createElement("rpl-dialog-sheet");
    modal.id = "desktop-dynamic-upsell";
    doc.body.classList.add("rpl-scroll-lock");
    doc.body.appendChild(modal);

    await waitForObserver();

    expect(doc.querySelector("rpl-dialog-sheet#desktop-dynamic-upsell")).toBeNull();
    expect(doc.body.classList.contains("rpl-scroll-lock")).toBe(false);
    installed.disconnect();
  });

  it("removes the mobile sign-in sheet along with its detached portal", function test() {
    const doc = setup(`<body class="rpl-scroll-lock"><main>Public post</main>
      <configured-xpromo-modal data-xpromo-view-san="xpromo|view|page_fade_blocking">
        <rpl-bottom-sheet dialog-id="sheet" open></rpl-bottom-sheet>
      </configured-xpromo-modal>
      <div id="sheet" class="rpl-bottom-sheet"></div></body>`);

    const result = blocker.cleanup(doc);

    expect(result.removed).toBe(2);
    expect(doc.querySelector("configured-xpromo-modal, #sheet")).toBeNull();
    expect(doc.body.classList.contains("rpl-scroll-lock")).toBe(false);
  });

  it("keeps the scroll lock while an unrelated dialog is open", function test() {
    const doc = setup(`<body class="rpl-scroll-lock"><div id="desktop-dynamic-upsell-dialog"></div>
      <div id="other" aria-modal="true">Dialog</div></body>`);

    blocker.cleanup(doc);

    expect(doc.querySelector("#other")).not.toBeNull();
    expect(doc.body.classList.contains("rpl-scroll-lock")).toBe(true);
  });

  it("reveals supplied media but leaves spoilers blurred", function test() {
    const doc = setup(`<body><shreddit-blurred-container reason="nsfw" blurred></shreddit-blurred-container>
      <shreddit-blurred-container reason="spoiler" blurred></shreddit-blurred-container></body>`);

    expect(blocker.cleanup(doc).revealed).toBe(1);
    expect(doc.querySelector("[reason='nsfw']").hasAttribute("blurred")).toBe(false);
    expect(doc.querySelector("[reason='spoiler']").hasAttribute("blurred")).toBe(true);
  });

  // Desktop login modal as Reddit served it in December 2026. The dialog's id is
  // random, so only the host's tracking context identifies it. Its blur is in the dialog's shadow root.
  const WALL_ID = "configured-xpromo-0c427757_d9ed--9ca4b149-fa6c";
  function wallHost(name) {
    const context = JSON.stringify({ action_info: {}, experience: { name: name } }).replaceAll('"', "&quot;");
    return `<configured-xpromo-modal data-faceplate-tracking-context="${context}">
      <rpl-dialog dialog-id="${WALL_ID}" dialog-classname="configured-xpromo configured-xpromo-modal" overlay-blur="" blocking="" queued=""></rpl-dialog>
    </configured-xpromo-modal>`;
  }
  const WALL_DIALOG = `<div id="${WALL_ID}" class="rpl-dialog configured-xpromo configured-xpromo-modal">
    <rpl-modal-card><h3 slot="title">Log in</h3></rpl-modal-card></div>`;

  it("removes the desktop login modal and restores scrolling", function test() {
    const doc = setup(`<body class="rpl-scroll-lock"><shreddit-app><main>News post</main>
      ${wallHost("nsfw_blocking_desktop")}${WALL_DIALOG}</shreddit-app></body>`);

    expect(blocker.cleanup(doc).removed).toBe(2);
    expect(doc.querySelector("configured-xpromo-modal, .rpl-dialog")).toBeNull();
    expect(doc.body.classList.contains("rpl-scroll-lock")).toBe(false);
    expect(doc.querySelector("main").textContent).toBe("News post");
  });

  it("removes a wall dialog that Reddit opens after its host is gone", async function test() {
    const doc = setup("<body><shreddit-app></shreddit-app></body>");
    const installed = blocker.install(dom.window);
    const app = doc.querySelector("shreddit-app");
    app.insertAdjacentHTML("beforeend", wallHost("nsfw_blocking_desktop"));
    await waitForObserver();
    doc.body.classList.add("rpl-scroll-lock");
    app.insertAdjacentHTML("beforeend", WALL_DIALOG);
    await waitForObserver();

    expect(doc.querySelector("configured-xpromo-modal, .rpl-dialog")).toBeNull();
    expect(doc.body.classList.contains("rpl-scroll-lock")).toBe(false);
    installed.disconnect();
  });

  it("recognises the wall when its tracking context is set later", async function test() {
    const doc = setup(`<body>${wallHost("")}${WALL_DIALOG}</body>`);
    const installed = blocker.install(dom.window);
    expect(doc.querySelector(".rpl-dialog")).not.toBeNull();
    doc.querySelector("configured-xpromo-modal").setAttribute("data-faceplate-tracking-context", '{"experience":{"name":"nsfw_blocking_desktop"}}');
    await waitForObserver();

    expect(doc.querySelector("configured-xpromo-modal, .rpl-dialog")).toBeNull();
    installed.disconnect();
  });

  it("keeps other promotional dialogs", function test() {
    const doc = setup(`<body class="rpl-scroll-lock">${wallHost("some_other_promo")}${WALL_DIALOG}</body>`);

    expect(blocker.cleanup(doc).removed).toBe(0);
    expect(doc.querySelector(".rpl-dialog")).not.toBeNull();
  });

  it("hides Google's sign-in box without touching the page or Google's login button", function test() {
    const css = readFileSync(new URL("../src/content.css", import.meta.url), "utf8");
    const doc = setup(`<head><style>${css}</style></head><body><main>Public post</main>
      <div id="credential_picker_container" style="position: fixed; display: block"><iframe title="Sign in with Google Dialog"></iframe></div>
      <iframe id="credential_picker_iframe" style="display: block"></iframe>
      <div class="g_id_signin"><iframe title="Sign in with Google Button"></iframe></div></body>`);
    const display = (selector) => dom.window.getComputedStyle(doc.querySelector(selector)).display;

    expect(display("#credential_picker_container")).toBe("none");
    expect(display("#credential_picker_iframe")).toBe("none");
    expect(display(".g_id_signin")).not.toBe("none");
    expect(display("main")).not.toBe("none");
  });
});
