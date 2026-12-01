// Finds the page's playing audio/video and reports it to NotchIsland through the extension.
// Reports only while something is (or recently was) playing, so idle tabs cost nothing.
(() => {
  let lastPlayed = 0;
  let heartbeat = null;

  const media = () => {
    const all = Array.from(document.querySelectorAll("video, audio"));
    const playing = all.find((m) => !m.paused && !m.ended && m.readyState > 2);
    if (playing) return playing;
    // The biggest one (the main player) when paused.
    return all.sort((a, b) => (b.clientWidth * b.clientHeight) - (a.clientWidth * a.clientHeight))[0];
  };

  const site = () => {
    const host = location.hostname.replace(/^www\./, "");
    if (host.includes("youtube")) return "YouTube";
    if (host.includes("soundcloud")) return "SoundCloud";
    if (host.includes("spotify")) return "Spotify Web";
    if (host.includes("music.apple")) return "Apple Music Web";
    if (host.includes("twitch")) return "Twitch";
    if (host.includes("netflix")) return "Netflix";
    if (host.includes("bandcamp")) return "Bandcamp";
    return host;
  };

  const state = () => {
    const m = media();
    if (!m) return null;
    const meta = navigator.mediaSession && navigator.mediaSession.metadata;
    const art = meta && meta.artwork && meta.artwork.length ? meta.artwork[meta.artwork.length - 1].src : "";
    let title = (meta && meta.title) || document.title.replace(/ - YouTube$/, "");
    return {
      title,
      artist: (meta && meta.artist) || site(),
      artwork: art,
      site: site(),
      playing: !m.paused && !m.ended,
      position: isFinite(m.currentTime) ? m.currentTime : 0,
      duration: isFinite(m.duration) ? m.duration : 0
    };
  };

  const report = () => {
    const s = state();
    if (!s) return;
    if (s.playing) lastPlayed = Date.now();
    try {
      chrome.runtime.sendMessage({ type: "state", state: s });
    } catch (e) {
      stop(); // Extension was reloaded.
    }
    // Keep checking in (for commands) until it's been paused for 10 minutes.
    if (!s.playing && Date.now() - lastPlayed > 10 * 60 * 1000) stop();
  };

  const start = () => {
    if (heartbeat) return;
    heartbeat = setInterval(report, 1500);
  };

  const stop = () => {
    if (heartbeat) clearInterval(heartbeat);
    heartbeat = null;
    try { chrome.runtime.sendMessage({ type: "stopped" }); } catch (e) {}
  };

  ["play", "playing", "pause", "ended", "seeked"].forEach((name) =>
    document.addEventListener(name, () => { report(); start(); }, true)
  );

  const click = (selectors) => {
    for (const s of selectors) {
      const el = document.querySelector(s);
      if (el) { el.click(); return true; }
    }
    return false;
  };

  chrome.runtime.onMessage.addListener((message) => {
    const m = media();
    switch (message.command) {
      case "playpause":
        if (m) { m.paused ? m.play() : m.pause(); }
        break;
      case "next":
        if (!click([".ytp-next-button", "[data-testid=control-button-skip-forward]", ".skipControl__next",
                    "[aria-label='Next']", "[aria-label='Next track']"]) && m) m.currentTime += 10;
        break;
      case "previous":
        if (!click(["[data-testid=control-button-skip-back]", ".skipControl__previous",
                    "[aria-label='Previous']", "[aria-label='Previous track']"]) && m) m.currentTime = Math.max(0, m.currentTime - 10);
        break;
      case "seek":
        if (m) m.currentTime = message.value;
        break;
    }
    setTimeout(report, 300);
  });

  window.addEventListener("pagehide", stop);
})();
