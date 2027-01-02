#if !SKERRY_NO_YOUTUBE && !SKERRY_NO_AD_BLOCK
import WebKit

/// Blocks ads in YouTube's embedded player. On by default, switched in Settings > YouTube, and described to users and to App Review.
/// Build with SKERRY_NO_AD_BLOCK to leave it out completely.
///
/// 1. Content rules stop requests to ad servers and hide banner ads.
/// 2. A script, run before YouTube's own, removes the ad schedule from the data the player receives, so there is nothing to play.
/// 3. If an ad starts anyway, the script presses Skip, or jumps to the ad's end when it can't be skipped.
///
/// It reads nothing about the viewer and sends nothing anywhere. YouTube can break it at any time by changing its player.
@MainActor
enum YouTubeAdBlock {
    /// Takes effect with the next page load. Returns false when WebKit refused the content rules; the script still works then.
    @discardableResult
    static func install(in controller: WKUserContentController) async -> Bool {
        remove(from: controller)
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        guard let list = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "youtube-ads", encodedContentRuleList: rules)
        else { return false }
        controller.add(list)
        return true
    }

    static func remove(from controller: WKUserContentController) {
        controller.removeAllUserScripts()
        controller.removeAllContentRuleLists()
    }

    static let rules = #"""
    [
      {"trigger": {"url-filter": "^https?://([^/]+\\.)?doubleclick\\.net/"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^https?://([^/]+\\.)?googlesyndication\\.com/"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^https?://([^/]+\\.)?googleadservices\\.com/"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^https?://imasdk\\.googleapis\\.com/"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^https?://([^/]+\\.)?youtube\\.com/pagead/"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^https?://([^/]+\\.)?youtube\\.com/api/stats/ads"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": "^https?://([^/]+\\.)?youtube\\.com/get_midroll_info"}, "action": {"type": "block"}},
      {"trigger": {"url-filter": ".*", "if-domain": ["*youtube.com", "*youtube-nocookie.com"]}, "action": {"type": "css-display-none", "selector": ".ytp-ad-overlay-container, .ytp-ad-image-overlay"}}
    ]
    """#

    static let script = #"""
    (() => {
      "use strict";
      const host = location.hostname;
      const isPlayer = ["youtube.com", "youtube-nocookie.com"].some(d => host === d || host.endsWith("." + d));
      if (!isPlayer || window.__skerryAds) return;
      Object.defineProperty(window, "__skerryAds", { value: true });

      const AD_KEYS = ["adPlacements", "adSlots", "playerAds", "adBreakHeartbeatParams"];
      const prune = value => {
        if (!value || typeof value !== "object") return value;
        for (const part of Array.isArray(value) ? value : [value]) {
          if (!part || typeof part !== "object") continue;
          for (const response of [part, part.playerResponse]) {
            if (!response || typeof response !== "object") continue;
            for (const key of AD_KEYS) if (key in response) delete response[key];
          }
        }
        return value;
      };

      const parse = JSON.parse;
      JSON.parse = function (text, reviver) { return prune(parse.call(this, text, reviver)); };
      const json = Response.prototype.json;
      Response.prototype.json = function () { return json.call(this).then(prune); };
      let initial;
      Object.defineProperty(window, "ytInitialPlayerResponse", {
        configurable: true, get: () => initial, set: v => { initial = prune(v); }
      });

      let mutedByUs = false;
      const check = () => {
        const player = document.querySelector(".html5-video-player");
        const video = player && player.querySelector("video");
        if (!video) return;
        if (!player.classList.contains("ad-showing")) {
          if (mutedByUs) { video.muted = false; mutedByUs = false; }
          return;
        }
        if (!video.muted) { video.muted = true; mutedByUs = true; }
        const skip = player.querySelector(".ytp-skip-ad-button, .ytp-ad-skip-button-modern, .ytp-ad-skip-button");
        if (skip) skip.click();
        if (Number.isFinite(video.duration) && video.duration > 0 && video.currentTime < video.duration - 0.1) {
          video.currentTime = video.duration;
        }
      };
      setInterval(check, 250);
    })();
    """#
}
#endif
