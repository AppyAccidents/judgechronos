// Judge Chronos - Safari Content Script
// Tracks page changes and sends data to the background script.

(function() {
  'use strict';

  function extractDomain(url) {
    try {
      return new URL(url).hostname.replace(/^www\./, '');
    } catch (error) {
      return url;
    }
  }

  function sendPageInfo(isActive = true) {
    const message = {
      type: 'PAGE_UPDATE',
      browser: 'safari',
      url: window.location.href,
      title: document.title,
      domain: extractDomain(window.location.href),
      timestamp: new Date().toISOString(),
      tabId: null,
      windowFocused: isActive && document.visibilityState === 'visible'
    };

    try {
      chrome.runtime.sendMessage(message, () => void chrome.runtime.lastError);
    } catch (error) {
      console.error('[Judge Chronos Safari] Failed to send message:', error);
    }
  }

  function handleVisibilityChange() {
    if (document.visibilityState === 'visible') {
      sendPageInfo(true);
      return;
    }
    chrome.runtime.sendMessage({
      type: 'PAGE_HIDDEN',
      browser: 'safari',
      url: window.location.href,
      timestamp: new Date().toISOString()
    }, () => void chrome.runtime.lastError);
  }

  function observeUrlChanges() {
    let lastUrl = location.href;
    new MutationObserver(() => {
      if (location.href === lastUrl) return;
      lastUrl = location.href;
      setTimeout(() => sendPageInfo(true), 500);
    }).observe(document, { subtree: true, childList: true });
  }

  function observeTitleChanges() {
    const titleElement = document.querySelector('head > title');
    if (!titleElement) return;
    new MutationObserver(() => sendPageInfo(true))
      .observe(titleElement, { subtree: true, childList: true, characterData: true });
  }

  function init() {
    sendPageInfo(true);
    document.addEventListener('visibilitychange', handleVisibilityChange);
    window.addEventListener('focus', () => sendPageInfo(true));
    window.addEventListener('blur', () => {
      chrome.runtime.sendMessage({
        type: 'PAGE_BLUR',
        browser: 'safari',
        url: window.location.href,
        timestamp: new Date().toISOString()
      }, () => void chrome.runtime.lastError);
    });
    observeUrlChanges();
    observeTitleChanges();
    setInterval(() => {
      if (document.visibilityState === 'visible') {
        sendPageInfo(true);
      }
    }, 30000);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
