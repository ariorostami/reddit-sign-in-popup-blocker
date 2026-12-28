import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import { JSDOM } from "jsdom";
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

  it("reveals supplied nsfw media but leaves spoilers blurred", function test() {
    const doc = setup(`<body><shreddit-blurred-container reason="nsfw" blurred></shreddit-blurred-container>
      <shreddit-blurred-container reason="spoiler" blurred></shreddit-blurred-container></body>`);

    expect(blocker.cleanup(doc).revealed).toBe(1);
    expect(doc.querySelector("[reason='nsfw']").hasAttribute("blurred")).toBe(false);
    expect(doc.querySelector("[reason='spoiler']").hasAttribute("blurred")).toBe(true);
  });
});
