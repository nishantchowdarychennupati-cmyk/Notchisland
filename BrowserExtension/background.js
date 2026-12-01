// Relays what each tab is playing to NotchIsland (running on this Mac only) and passes
// play/pause/next/previous/seek commands back to the tab.
const ENDPOINT = "http://127.0.0.1:52741";

async function post(path, body) {
  try {
    const response = await fetch(ENDPOINT + path, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-NotchIsland": "1" },
      body: JSON.stringify(body)
    });
    return await response.json();
  } catch (e) {
    return null; // NotchIsland isn't running; try again on the next update.
  }
}

chrome.runtime.onMessage.addListener((message, sender) => {
  const tabId = sender.tab && sender.tab.id;
  if (tabId === undefined) return;
  if (message.type === "state") {
    post("/state", { ...message.state, tabId }).then((reply) => {
      if (reply && reply.command) {
        chrome.tabs.sendMessage(tabId, { command: reply.command, value: reply.value || 0 });
      }
    });
  } else if (message.type === "stopped") {
    post("/stopped", { tabId });
  }
});

chrome.tabs.onRemoved.addListener((tabId) => post("/stopped", { tabId }));
