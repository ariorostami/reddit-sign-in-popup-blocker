(function startContentScript(root) {
  "use strict";

  // Firefox's isolated content-script global is not always the window wrapper.
  // Use the same global object that blocker.js uses to export its API.
  if (root.__redditLoggedOutUpsellBlockerInstalled || !root.RedditLoggedOutUpsellBlocker) return;
  root.__redditLoggedOutUpsellBlocker = root.RedditLoggedOutUpsellBlocker.install(window);
  root.__redditLoggedOutUpsellBlockerInstalled = true;
})(typeof globalThis !== "undefined" ? globalThis : window);
