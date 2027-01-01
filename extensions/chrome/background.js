const LOOPBACK_ENDPOINT = 'http://127.0.0.1:8765';
const TOKEN_KEY = 'judgeChronosBridgeToken';

async function getBridgeToken() {
  const stored = await chrome.storage.local.get(TOKEN_KEY);
  return stored[TOKEN_KEY] || '';
}

async function sendToHost(message) {
  const token = await getBridgeToken();
  if (!token) {
    throw new Error('Missing bridge token');
  }

  const response = await fetch(LOOPBACK_ENDPOINT, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Judge-Chronos-Token': token
    },
    body: JSON.stringify(message)
  });

  return response.ok;
}

function normalizedDomain(url) {
  try {
    return new URL(url).hostname.replace(/^www\./, '');
  } catch (error) {
    return null;
  }
}

async function sendSafe(message) {
  try {
    return await sendToHost(message);
  } catch (error) {
    console.error('[Judge Chronos] Failed to send message:', error);
    return false;
  }
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (sender.tab) {
    message.tabId = sender.tab.id;
  }

  switch (message.type) {
    case 'PAGE_UPDATE':
      sendSafe({
        type: 'URL_ACTIVE',
        browser: 'chrome',
        url: message.url,
        title: message.title,
        domain: message.domain,
        timestamp: message.timestamp,
        tabId: String(message.tabId ?? ''),
        windowFocused: message.windowFocused
      }).then((ok) => sendResponse({ received: ok }));
      return true;
    case 'PAGE_HIDDEN':
      sendSafe({
        type: 'URL_INACTIVE',
        browser: 'chrome',
        url: message.url,
        timestamp: message.timestamp,
        tabId: String(message.tabId ?? '')
      }).then((ok) => sendResponse({ received: ok }));
      return true;
    case 'PAGE_BLUR':
      sendSafe({
        type: 'BROWSER_BLUR',
        browser: 'chrome',
        timestamp: message.timestamp
      }).then((ok) => sendResponse({ received: ok }));
      return true;
    case 'HEALTH_CHECK':
      sendSafe({
        type: 'CONNECTED',
        browser: 'chrome',
        timestamp: new Date().toISOString()
      }).then((ok) => sendResponse({ received: ok }));
      return true;
    case 'CONFIGURE_TOKEN':
      chrome.storage.local.set({ [TOKEN_KEY]: message.token ?? '' }).then(() => {
        sendResponse({ saved: true });
      });
      return true;
    case 'READ_TOKEN':
      getBridgeToken().then((token) => sendResponse({ token }));
      return true;
    default:
      break;
  }

  sendResponse({ received: false });
  return false;
});

chrome.tabs.onActivated.addListener((activeInfo) => {
  chrome.tabs.get(activeInfo.tabId, async (tab) => {
    if (chrome.runtime.lastError || !tab?.url) return;
    const domain = normalizedDomain(tab.url);
    if (!domain) return;
    await sendSafe({
      type: 'URL_ACTIVE',
      browser: 'chrome',
      url: tab.url,
      title: tab.title,
      domain,
      timestamp: new Date().toISOString(),
      tabId: String(activeInfo.tabId),
      windowFocused: true
    });
  });
});

chrome.tabs.onUpdated.addListener((tabId, changeInfo, tab) => {
  if (changeInfo.status !== 'complete' || !tab.active || !tab.url) return;
  const domain = normalizedDomain(tab.url);
  if (!domain) return;
  sendSafe({
    type: 'URL_ACTIVE',
    browser: 'chrome',
    url: tab.url,
    title: tab.title,
    domain,
    timestamp: new Date().toISOString(),
    tabId: String(tabId),
    windowFocused: true
  });
});

chrome.tabs.onRemoved.addListener((tabId) => {
  sendSafe({
    type: 'TAB_CLOSED',
    browser: 'chrome',
    tabId: String(tabId),
    timestamp: new Date().toISOString()
  });
});

chrome.windows.onFocusChanged.addListener((windowId) => {
  if (windowId === chrome.windows.WINDOW_ID_NONE) {
    sendSafe({
      type: 'BROWSER_BLUR',
      browser: 'chrome',
      timestamp: new Date().toISOString()
    });
    return;
  }

  chrome.tabs.query({ active: true, windowId }, (tabs) => {
    const tab = tabs[0];
    if (!tab?.url) return;
    const domain = normalizedDomain(tab.url);
    if (!domain) return;
    sendSafe({
      type: 'URL_ACTIVE',
      browser: 'chrome',
      url: tab.url,
      title: tab.title,
      domain,
      timestamp: new Date().toISOString(),
      tabId: String(tab.id),
      windowFocused: true
    });
  });
});

chrome.runtime.onStartup.addListener(() => {
  sendSafe({
    type: 'CONNECTED',
    browser: 'chrome',
    timestamp: new Date().toISOString()
  });
});

chrome.runtime.onInstalled.addListener(() => {
  sendSafe({
    type: 'CONNECTED',
    browser: 'chrome',
    timestamp: new Date().toISOString()
  });
});
