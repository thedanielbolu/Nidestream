// Floating "Download video" button over large videos, plus toasts from the background script.
(() => {
  if (window.__nidestreamLoaded) return;
  window.__nidestreamLoaded = true;

  let host = null;
  let button = null;
  let toastBox = null;
  let current = null;
  let hideTimer = null;

  const STYLES = `
    /* Mercury's dark floating glass, whatever the page's theme. The tokens sit on the two
       capsules themselves, where no rule of the page can reach them. */
    .glass {
      --accent: #6ebeff; --label: #ffffff; --glass: #1d1c1e; --glass-fill: rgba(33, 31, 34, 0.86); --card-edge-strong: rgba(255, 255, 255, 0.5);
      --shadow-glass:
        inset 0 0.5px 0 rgba(255, 255, 255, 0.1), inset 0 -0.5px 0 rgba(255, 255, 255, 0.1),
        inset 0 1px 0 rgba(255, 255, 255, 0.09), inset 0 -1px 0 rgba(255, 255, 255, 0.09),
        inset 0 3px 4px -1px rgba(255, 255, 255, 0.04), inset 0 -3px 4px -1px rgba(255, 255, 255, 0.04);
      --duration-hover: 210ms; --ease-smooth: cubic-bezier(0.23, 0.16, 0.16, 0.97);

      position: fixed; box-sizing: border-box; display: inline-flex; align-items: center; margin: 0; border: 0; border-radius: 999px;
      color-scheme: dark; color: var(--label); background: var(--glass-fill); box-shadow: var(--shadow-glass);
      -webkit-backdrop-filter: blur(20px) saturate(1.5); backdrop-filter: blur(20px) saturate(1.5);
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif; font-weight: 600; -webkit-font-smoothing: antialiased;
      transition: opacity var(--duration-hover) var(--ease-smooth), transform var(--duration-hover) var(--ease-smooth), filter var(--duration-hover) var(--ease-smooth), visibility 0s;
    }
    /* Forms and dissolves. */
    .glass:not(.show) { opacity: 0; transform: scale(0.92); filter: blur(5px); visibility: hidden; pointer-events: none; transition-delay: 0s, 0s, 0s, var(--duration-hover); }
    .glass svg { display: block; flex: none; fill: none; stroke: currentColor; stroke-linecap: round; stroke-linejoin: round; color: var(--accent); }

    button { gap: 6px; height: 36px; padding: 0 14px 0 12px; font-size: 13px; line-height: 16px; white-space: nowrap; cursor: pointer; -webkit-tap-highlight-color: transparent; }
    button.show:active { transform: scale(1.06); }
    button:focus-visible { outline: 2px solid var(--accent); outline-offset: 0; } /* touches the dark glass, so it shows on white pages too */

    .toast { right: 18px; bottom: 18px; gap: 8px; min-height: 44px; max-width: min(340px, calc(100vw - 36px)); padding: 10px 20px; font-size: 14px; line-height: 17px; text-align: center; text-wrap: balance; pointer-events: none; }
    .toast:not(.sent) svg { display: none; }

    @media (prefers-reduced-transparency: reduce) {
      .glass { background: var(--glass); -webkit-backdrop-filter: none; backdrop-filter: none; }
    }
    @media (prefers-contrast: more) {
      .glass { box-shadow: inset 0 0 0 1px var(--card-edge-strong); }
    }
    @media (prefers-reduced-motion: reduce) {
      .glass:not(.show) { transform: none; filter: none; }
      button.show:active { transform: none; }
    }`;

  // As a sheet of its own: Firefox applies the page's policy to a <style> element, and a strict one blocks it.
  function addStyles(root) {
    try {
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(STYLES);
      root.adoptedStyleSheets = [sheet];
    } catch {
      const style = document.createElement("style");
      style.textContent = STYLES;
      root.prepend(style);
    }
  }

  function ensureUI() {
    if (host) return;
    host = document.createElement("nidestream-overlay");
    host.style.cssText = "all: initial; position: fixed; inset: 0 auto auto 0; width: 0; height: 0; z-index: 2147483647;";
    const root = host.attachShadow({ mode: "closed" });
    root.innerHTML = `
      <button type="button" class="glass" title="Download with Nidestream">
        <svg width="18" height="18" viewBox="0 0 24 24" stroke-width="2.4" aria-hidden="true"><path d="M12 4v11M7 10.4l5 4.9 5-4.9M5.5 19.6h13"/></svg>
        Download video
      </button>
      <div class="toast glass" role="status">
        <svg width="18" height="18" viewBox="0 0 24 24" stroke-width="2.8" aria-hidden="true"><path d="M4.8 12.8l4.6 4.7L19.2 6.8"/></svg>
        <span></span>
      </div>`;
    addStyles(root);
    button = root.querySelector("button");
    toastBox = root.querySelector(".toast");
    button.style.display = toastBox.style.display = "none";
    button.addEventListener("mouseenter", () => clearTimeout(hideTimer));
    button.addEventListener("mouseleave", scheduleHide);
    button.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      const video = current;
      if (!video) return;
      chrome.runtime.sendMessage({ type: "videoButton", src: video.currentSrc || video.src || "", title: document.title }, (response) => {
        if (chrome.runtime.lastError) return;
        if (response?.error) showToast(response.error);
        else showToast("Sent to Nidestream", true);
      });
    });
    (document.body || document.documentElement).appendChild(host);
  }

  // Hidden on the element itself once it has dissolved, so that it goes even where the styles were blocked.
  function appear(element) {
    clearTimeout(element._gone);
    element.style.display = "";
    void element.offsetWidth; // one that wasn't there a moment ago still has to form
    element.classList.add("show");
  }

  function dissolve(element) {
    element.classList.remove("show");
    clearTimeout(element._gone);
    element._gone = setTimeout(() => { element.style.display = "none"; }, 260);
  }

  function showToast(text, sent = false) {
    ensureUI();
    toastBox.classList.toggle("sent", sent);
    toastBox.querySelector("span").textContent = text;
    appear(toastBox);
    clearTimeout(toastBox._timer);
    toastBox._timer = setTimeout(() => dissolve(toastBox), 3200);
  }

  function place(video) {
    const rect = video.getBoundingClientRect();
    button.style.display = ""; // it has no width while it's hidden
    button.style.top = `${Math.max(rect.top + 10, 6)}px`;
    button.style.left = `${Math.max(rect.right - button.offsetWidth - 10, 6)}px`;
    appear(button);
  }

  function scheduleHide() {
    clearTimeout(hideTimer);
    hideTimer = setTimeout(() => {
      if (button) dissolve(button);
      current = null;
    }, 1200);
  }

  function videoAt(x, y) {
    for (const video of document.querySelectorAll("video")) {
      const r = video.getBoundingClientRect();
      if (r.width >= 240 && r.height >= 135 && x >= r.left && x <= r.right && y >= r.top && y <= r.bottom) return video;
    }
    return null;
  }

  let pending = false;
  document.addEventListener("mousemove", (event) => {
    if (pending) return;
    pending = true;
    requestAnimationFrame(() => {
      pending = false;
      const video = videoAt(event.clientX, event.clientY);
      if (video) {
        ensureUI();
        clearTimeout(hideTimer);
        current = video;
        place(video);
      } else if (current) {
        scheduleHide();
      }
    });
  }, { passive: true, capture: true });

  window.addEventListener("scroll", () => { if (current && button) place(current); }, { passive: true, capture: true });

  chrome.runtime.onMessage.addListener((message) => {
    if (message?.type === "nidestream-toast") showToast(message.text);
  });
})();
