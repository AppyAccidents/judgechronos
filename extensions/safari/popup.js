function setStatus(message, isError = false) {
  const status = document.getElementById('status');
  status.textContent = message;
  status.style.color = isError ? '#b91c1c' : '#475569';
}

function loadToken() {
  chrome.runtime.sendMessage({ type: 'READ_TOKEN' }, (response) => {
    if (chrome.runtime.lastError) {
      setStatus('Unable to read the saved token.', true);
      return;
    }
    document.getElementById('token').value = response?.token || '';
    if (response?.token) {
      setStatus('Bridge token loaded. Use Check Connection to confirm Safari can reach the app.');
    }
  });
}

function saveToken() {
  const token = document.getElementById('token').value.trim();
  chrome.runtime.sendMessage({ type: 'CONFIGURE_TOKEN', token }, (response) => {
    if (chrome.runtime.lastError || !response?.saved) {
      setStatus('Failed to save the bridge token.', true);
      return;
    }
    setStatus(token ? 'Bridge token saved locally in Safari.' : 'Bridge token cleared.');
  });
}

function checkConnection() {
  chrome.runtime.sendMessage({ type: 'HEALTH_CHECK' }, (response) => {
    if (chrome.runtime.lastError || !response?.received) {
      setStatus('Judge Chronos did not accept the connection. Make sure the app is running, browser tracking is enabled, and the token matches.', true);
      return;
    }
    setStatus('Judge Chronos accepted the connection.');
  });
}

document.addEventListener('DOMContentLoaded', () => {
  document.getElementById('saveToken').addEventListener('click', saveToken);
  document.getElementById('checkConnection').addEventListener('click', checkConnection);
  loadToken();
});
