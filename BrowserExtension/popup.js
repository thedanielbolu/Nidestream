const statusLine = document.getElementById("status");
const capture = document.getElementById("capture");
const list = document.getElementById("media");
const empty = document.getElementById("empty");
const startButton = document.getElementById("start");
const startLabel = startButton.querySelector(".row-title");
const rowTemplate = document.getElementById("mediaRow").content.firstElementChild;

function send(message) {
  return new Promise((resolve) => chrome.runtime.sendMessage(message, (response) => resolve(response || {})));
}

// Sets new text and fades it in (the .swap animation in popup.css). A percentage
// ticking up is the same wording, so it changes without a fade.
function setText(element, text) {
  const before = element.textContent;
  if (before === text) return;
  element.textContent = text;
  if (before.replace(/\d+/g, "") === text.replace(/\d+/g, "")) return;
  element.classList.remove("swap");
  void element.offsetWidth; // restart the animation
  element.classList.add("swap");
}

function formatSize(bytes) {
  if (!bytes) return "";
  const units = ["B", "KB", "MB", "GB"];
  let value = bytes;
  let unit = 0;
  while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit += 1; }
  return `${value.toFixed(value < 10 && unit > 0 ? 1 : 0)} ${units[unit]}`;
}

const VIDEO = /^(mp4|m4v|webm|mkv|mov|avi|flv|wmv|ts)$/;
const AUDIO = /^(mp3|m4a|aac|ogg|oga|opus|wav|flac)$/;

function extensionOf(name) {
  const match = (name || "").match(/\.([a-z0-9]{1,5})$/i);
  return match ? match[1].toLowerCase() : "";
}

// "MKV" and "Video" rather than the server's MIME type, which is often just
// application/octet-stream ("some bytes").
function describe(item, fileName) {
  if (item.type === "hls") return { tag: "HLS", kind: "Video stream" };
  const ext = extensionOf(fileName);
  const mime = item.type || "";
  const kind = VIDEO.test(ext) || mime.startsWith("video/") ? "Video" : AUDIO.test(ext) || mime.startsWith("audio/") ? "Audio" : "File";
  return { tag: (ext || kind).toUpperCase().slice(0, 5), kind };
}

function nameOf(url) {
  try {
    const path = new URL(url).pathname.split("/").filter(Boolean).pop();
    return decodeURIComponent(path || url);
  } catch {
    return url;
  }
}

// How the end of a row reads for what Nidestream has: [label, style, clickable, mark on the tile].
function control(item, status, supported) {
  switch (status?.state) {
    case "downloading": return [`Downloading ${Math.floor((status.progress || 0) * 100)}%`, "progress", false];
    case "queued": return ["Queued", "", false];
    case "paused": return ["Resume", "action", true];
    case "failed": return ["Retry", "action", true, "failed"];
    case "completed": return ["Downloaded", "", false, "done"];
  }
  if (!supported && item.sent) return ["Sent", "", false];
  return ["Download", "action", true];
}

const AFTER_SEND = { added: "Sent", existing: "Already downloading", resumed: "Resumed", downloaded: "Downloaded" };

// Draws the end of a row. While downloading only the ring and "37%" show; the full words stay
// as the button's accessible name.
function setControl(row, text, style, clickable, mark) {
  const button = row.querySelector("button");
  const percent = style === "progress" ? text.match(/\d+%/)?.[0] : null;
  button.className = style;
  button.disabled = !clickable;
  setText(button.querySelector(".text"), percent || text);
  if (percent) button.setAttribute("aria-label", text);
  else button.removeAttribute("aria-label");
  if (mark) row.dataset.mark = mark;
  else delete row.dataset.mark;
}

// Problems are told in the status line. The page may have scrolled away from it, so go back up.
function showProblem(text) {
  statusLine.className = "bad";
  statusLine.textContent = text;
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  scrollTo({ top: 0, behavior: still ? "auto" : "smooth" });
}

async function render() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  const status = await send({ type: "status" });
  statusLine.className = status.online ? "ok" : "";
  setText(statusLine, status.online ? "Connected to the app" : "Nidestream isn't running. It starts by itself when you download a file.");
  startButton.hidden = status.online;
  capture.checked = !!status.captureEnabled;
  requestAnimationFrame(() => requestAnimationFrame(() => capture.classList.add("ready"))); // slides from now on

  const { items = [] } = tab ? await send({ type: "listMedia", tabId: tab.id }) : {};
  list.replaceChildren();
  empty.hidden = items.length > 0;
  const rows = [];
  for (const item of items) {
    const row = rowTemplate.cloneNode(true);
    row.style.setProperty("--m-order", rows.length);
    const tag = row.querySelector(".tag");
    const name = row.querySelector(".name");
    const meta = row.querySelector(".meta");
    const button = row.querySelector("button");
    name.title = item.url;
    const label = (fileName) => {
      const { tag: short, kind } = describe(item, fileName);
      tag.textContent = short;
      name.textContent = fileName;
      meta.textContent = [kind, formatSize(item.size)].filter(Boolean).join(" · ");
    };
    label(nameOf(item.url));
    setControl(row, "Download", "action", status.online);
    button.addEventListener("click", async () => {
      button.disabled = true;
      const result = await send({ type: "downloadItem", tabId: tab.id, item });
      if (result.error) {
        setControl(row, "Failed", "bad", false, "failed");
        showProblem(result.error);
      } else {
        setControl(row, AFTER_SEND[result.status] || "Sent", "", false, result.status === "downloaded" ? "done" : null);
      }
      item.sent = !result.error;
      setTimeout(update, 800);
    });
    list.append(row);
    rows.push({ item, label, row, button });
  }

  // Ask Nidestream what it already has, and keep the progress current while the popup is open.
  async function update() {
    if (!status.online || !rows.length) return;
    const { supported, items: known = {} } = await send({ type: "mediaStatus", urls: rows.map((r) => r.item.url) });
    let active = false;
    for (const { item, label, row, button } of rows) {
      const state = known[item.url];
      setControl(row, ...control(item, state, supported));
      if (state?.state === "downloading") button.style.setProperty("--progress", String(Math.min(Math.max(state.progress || 0, 0), 1)));
      else button.style.removeProperty("--progress");
      if (state?.fileName) label(state.fileName);
      active ||= state?.state === "downloading" || state?.state === "queued";
    }
    clearTimeout(update.timer);
    if (active) update.timer = setTimeout(update, 1000);
  }
  await update();

  document.getElementById("allLinks").disabled = !status.online || !tab;
  document.getElementById("allLinks").onclick = async () => {
    const result = await send({ type: "allLinks", tabId: tab.id });
    if (result.error) showProblem(result.error); else window.close();
  };
}

capture.addEventListener("change", () => send({ type: "setCapture", value: capture.checked }));
startButton.addEventListener("click", async () => {
  startButton.disabled = true;
  setText(startLabel, "Starting…");
  const { online } = await send({ type: "start" });
  startButton.disabled = false;
  setText(startLabel, "Start Nidestream");
  if (online) render();
  else statusLine.textContent = "Couldn't start Nidestream. Open it once from your Applications folder, then try again.";
});
render();
