/* global window, document */
(function initRedditUpsellBlocker(root, factory) {
  if (typeof module === "object" && module.exports) {
    module.exports = factory();
  } else {
    root.RedditLoggedOutUpsellBlocker = factory();
  }
})(typeof globalThis !== "undefined" ? globalThis : window, function createBlocker() {
  "use strict";

  const VERSION = "1.3.1";
  const BLOCKER_SELECTORS = [
    "#desktop-dynamic-upsell-dialog",
    "rpl-dialog-sheet#desktop-dynamic-upsell",
    "desktop-dynamic-upsell-modal",
    'configured-xpromo-modal[data-xpromo-view-san="xpromo|view|blocking_xpromo_nsfw_blocking"]',
    'configured-xpromo-modal[data-xpromo-view-san="xpromo|view|page_fade_blocking"]',
    // The "Mature Content" login wall. Its dialog has a random id; only the tracking context names it.
    'configured-xpromo-modal[data-faceplate-tracking-context*=\'"nsfw_blocking\']'
  ];
  const DEFERRED_BLOCKER_SELECTORS = ["name", "data-name", "id", "bundlename", "feature"].flatMap(function selectors(attribute) {
    return ["desktop_auth_blocking_upsell", "deferred-desktop_auth_blocking_upsell"].map(function selector(value) {
      return '[' + attribute + '="' + value + '"]';
    });
  });
  const QUERY_SELECTOR = BLOCKER_SELECTORS.concat(DEFERRED_BLOCKER_SELECTORS).join(",");
  const MEDIA_SELECTOR = 'shreddit-blurred-container[reason="nsfw"]';
  const MEDIA_GATE_SELECTOR = "xpromo-nsfw-blocking-container";
  const GATE_STYLE_ID = "rlub-media-gate-style";
  const ROUTE_EVENTS = ["popstate", "pushstate", "replacestate", "locationchange", "pageshow"];

  const removedDialogIds = new WeakMap(); // Document -> ids of dialogs whose host was removed.

  function dialogIds(doc) {
    if (!removedDialogIds.has(doc)) removedDialogIds.set(doc, new Set());
    return removedDialogIds.get(doc);
  }

  function queryAllWithin(rootNode, selector) {
    const matches = [];
    if (rootNode.nodeType === 1 && rootNode.matches(selector)) matches.push(rootNode);
    if (rootNode.querySelectorAll) matches.push(...rootNode.querySelectorAll(selector));
    return matches;
  }

  function removeElement(element) {
    if (!element || !element.parentNode) return false;
    // Closing native dialogs releases their top-layer backdrop and implicit inertness.
    if (element.localName === "dialog" && typeof element.close === "function") element.close();
    element.remove();
    return true;
  }

  function removeBlocker(element, doc) {
    // Desktop dialogs and mobile bottom sheets render outside the xpromo host.
    // Resolve only IDs owned by this blocker; other dialogs must remain intact.
    let removed = 0;
    queryAllWithin(element, "rpl-dialog[dialog-id], rpl-bottom-sheet[dialog-id]").forEach(function removePortal(dialog) {
      const id = dialog.getAttribute("dialog-id");
      const portal = doc.getElementById(id);
      if (id) dialogIds(doc).add(id);
      if (portal && portal.classList.contains(dialog.localName) && !element.contains(portal)) {
        if (removeElement(portal)) removed += 1;
      }
      dialog.removeAttribute("open");
    });
    if (removeElement(element)) removed += 1;
    return removed;
  }

  function hasOtherDialog(doc) {
    return [...doc.querySelectorAll('dialog[open], [aria-modal="true"], .rpl-dialog, .rpl-bottom-sheet')].some(function visible(element) {
      const style = doc.defaultView.getComputedStyle(element);
      return !element.hidden && style.display !== "none" && style.visibility !== "hidden";
    });
  }

  function restoreScroll(doc) {
    if (hasOtherDialog(doc)) return false;
    let changed = false;
    [doc.body, doc.documentElement].forEach(function restore(element) {
      if (!element) return;
      if (element.classList.contains("rpl-scroll-lock")) {
        element.classList.remove("rpl-scroll-lock");
        changed = true;
      }
      if (element.style.overflow === "hidden") {
        element.style.removeProperty("overflow");
        changed = true;
      }
      if (element.style.position === "fixed") {
        element.style.removeProperty("position");
        changed = true;
      }
    });
    return changed;
  }

  function revealMedia(rootNode, doc) {
    let revealed = 0;
    const containers = new Set(queryAllWithin(rootNode, MEDIA_SELECTOR));
    if (rootNode.nodeType === 1) {
      const ancestor = rootNode.closest(MEDIA_SELECTOR);
      if (ancestor) containers.add(ancestor);
    }
    containers.forEach(function reveal(container) {
      // Slot-mode previews can be server-blurred pixels. Reveal the real DOM
      // supplied by Reddit instead of rewriting signed image/video URLs.
      if (container.getAttribute("mode") === "slot" &&
          ![...container.children].some(function hasMedia(child) {
            return child.slot === "revealed" && child.childNodes.length > 0;
          })) return;
      let changed = false;
      ["blurred", "embed-obscured"].forEach(function clear(attribute) {
        if (container.hasAttribute(attribute)) {
          container.removeAttribute(attribute);
          changed = true;
        }
      });
      if (changed) revealed += 1;
      const gate = container.closest(MEDIA_GATE_SELECTOR);
      if (gate && gate.shadowRoot && !gate.shadowRoot.getElementById(GATE_STYLE_ID)) {
        const style = doc.createElement("style");
        style.id = GATE_STYLE_ID;
        style.textContent = ".prompt { display: none !important; }";
        gate.shadowRoot.appendChild(style);
      }
    });
    return revealed;
  }

  function cleanup(doc, roots) {
    const documentRef = doc || document;
    let removed = 0;
    let revealed = 0;
    const scanRoots = roots && roots.length ? roots : [documentRef];
    scanRoots.forEach(function scan(rootNode) {
      revealed += revealMedia(rootNode, documentRef);
      queryAllWithin(rootNode, QUERY_SELECTOR).forEach(function remove(element) {
        removed += removeBlocker(element, documentRef);
      });
      // Reddit can open a queued dialog after its host is already gone.
      queryAllWithin(rootNode, ".rpl-dialog[id], .rpl-bottom-sheet[id]").forEach(function removeLate(dialog) {
        if (dialogIds(documentRef).has(dialog.id) && removeElement(dialog)) removed += 1;
      });
    });
    return { removed: removed, revealed: revealed, scrollRestored: removed > 0 && restoreScroll(documentRef) };
  }

  function install(win) {
    const windowRef = win || window;
    const documentRef = windowRef.document;
    let frame = null;
    let fullScan = false;
    let disconnected = false;
    let unlockUntil = 0;
    const pendingRoots = new Set();
    const pendingGates = new Set();
    const observedShadows = new WeakSet();
    let shadowTimer = null;

    function watchGate(gate) {
      if (!gate.isConnected) { pendingGates.delete(gate); return; }
      if (gate.shadowRoot) {
        pendingGates.delete(gate);
        if (!observedShadows.has(gate.shadowRoot)) {
          observedShadows.add(gate.shadowRoot);
          observer.observe(gate.shadowRoot, { childList: true, subtree: true });
        }
      } else {
        pendingGates.add(gate);
      }
    }

    function discoverGates(roots) {
      (roots || [documentRef]).forEach(function discover(root) {
        queryAllWithin(root, MEDIA_GATE_SELECTOR).forEach(watchGate);
        if (root.nodeType === 1) {
          const gate = root.closest(MEDIA_GATE_SELECTOR);
          if (gate) watchGate(gate);
        }
      });
      // A custom element can attach its shadow root after its light DOM arrived;
      // that action itself generates no document MutationObserver notification.
      if (pendingGates.size && shadowTimer === null) {
        shadowTimer = windowRef.setTimeout(function checkShadows() {
          shadowTimer = null;
          if (disconnected) return;
          const gates = [...pendingGates];
          gates.forEach(watchGate);
          if (gates.length) scheduleCleanup(gates);
        }, 250);
      }
    }

    function runCleanup(roots) {
      discoverGates(roots);
      const result = cleanup(documentRef, roots);
      if (result.removed) unlockUntil = Date.now() + 1000;
      if (Date.now() < unlockUntil) restoreScroll(documentRef);
      return result;
    }

    function scheduleCleanup(roots) {
      if (disconnected) return;
      if (!roots) fullScan = true;
      else roots.forEach(function add(root) { pendingRoots.add(root); });
      if (frame !== null) return;
      frame = windowRef.requestAnimationFrame(function runScheduledCleanup() {
        frame = null;
        const scanRoots = fullScan ? undefined : [...pendingRoots];
        fullScan = false;
        pendingRoots.clear();
        runCleanup(scanRoots);
      });
    }

    const observer = new windowRef.MutationObserver(function handleMutations(mutations) {
      const roots = [];
      mutations.forEach(function inspect(mutation) {
        const root = mutation.target.getRootNode();
        if (root.host && root.host.matches(MEDIA_GATE_SELECTOR)) roots.push(root.host);
        if (mutation.type === "attributes") {
          if (mutation.target.matches(QUERY_SELECTOR + "," + MEDIA_SELECTOR) || mutation.target.closest(MEDIA_SELECTOR) ||
              (Date.now() < unlockUntil && [documentRef.body, documentRef.documentElement].includes(mutation.target))) {
            roots.push(mutation.target);
          }
        } else {
          mutation.addedNodes.forEach(function inspectNode(node) {
            if (node.nodeType === 1) roots.push(node);
          });
        }
      });
      if (roots.length) scheduleCleanup(roots);
    });
    observer.observe(documentRef, {
      childList: true, subtree: true, attributes: true,
      attributeFilter: ["class", "style", "id", "name", "data-name", "bundlename", "feature", "data-xpromo-view-san", "data-faceplate-tracking-context", "reason", "blurred", "embed-obscured", "slot", "mode"]
    });
    runCleanup();
    function routeChanged() { scheduleCleanup(); }
    ROUTE_EVENTS.forEach(function listen(event) { windowRef.addEventListener(event, routeChanged); });

    return {
      cleanup: function run() { return runCleanup(); },
      disconnect: function disconnect() {
        disconnected = true;
        observer.disconnect();
        if (frame !== null) windowRef.cancelAnimationFrame(frame);
        pendingRoots.clear();
        pendingGates.clear();
        if (shadowTimer !== null) windowRef.clearTimeout(shadowTimer);
        ROUTE_EVENTS.forEach(function unlisten(event) { windowRef.removeEventListener(event, routeChanged); });
      }
    };
  }

  return {
    VERSION: VERSION,
    BLOCKER_SELECTORS: BLOCKER_SELECTORS.slice(),
    DEFERRED_BLOCKER_SELECTORS: DEFERRED_BLOCKER_SELECTORS.slice(),
    cleanup: cleanup,
    install: install
  };
});
