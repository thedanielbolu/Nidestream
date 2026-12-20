// Stands in for the browser and for background.js when the store pictures are drawn: the app is
// running, and the page has two videos.
(() => {
  const page = "https://media.example.com/videos/sunrise-timelapse/";
  const items = [
    { url: page + "master.m3u8", type: "hls", size: null },
    { url: page + "sunrise-4k.mp4", type: "video/mp4", size: 412e6 },
  ];
  const answers = {
    status: { online: true, captureEnabled: true },
    listMedia: { items },
    mediaStatus: { supported: true, items: {} },
  };
  window.chrome = {
    runtime: {
      sendMessage: (message, reply) => { setTimeout(() => reply?.(answers[message.type] || {})); },
      onMessage: { addListener() {} },
    },
    tabs: { query: async () => [{ id: 1 }] },
  };
  // A browser makes the popup as tall as what is in it.
  if (document.querySelector("#media")) setInterval(() => parent.postMessage({ popupHeight: document.body.offsetHeight }, "*"), 100);
})();
