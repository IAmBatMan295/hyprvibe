// Pure helper logic for Polkit authentication state, PAM capability parsing,
// clamshell detection, and submission safety guards.

function promptLooksFingerprint(text) {
  var s = String(text || "").toLowerCase()
  return s.indexOf("finger") !== -1 || s.indexOf("fprint") !== -1 || s.indexOf("swipe") !== -1
}

function fingerprintConfiguredFromPamConfig(raw) {
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].replace(/^\s+|\s+$/g, "")
    if (!line || line.charAt(0) === "#") continue
    if (!line.match(/^auth\s+/)) continue
    if (line.indexOf("pam_fprintd.so") !== -1) return true
  }
  return false
}

function lidClosedFromState(raw) {
  var s = String(raw || "").toLowerCase()
  return s.indexOf("closed") !== -1
}

function authorizationLabel(message) {
  var text = String(message || "").trim()
  if (!text) return "Authentication required"
  var match = text.match(/^Authentication is (?:needed|required) to run [`']([^`']+)[`'] as /i)
  return match ? ("Authorize running '" + match[1] + "'") : text
}

function identityDisplayName(identity) {
  if (!identity) return ""
  var display = String(identity.displayName || "").trim()
  if (display) return display
  var name = String(identity.name || "").trim()
  return name
}

function canSubmitResponse(flow, submitting) {
  if (!flow || submitting) return false
  if (flow.isCompleted || flow.isCancelled) return false
  return flow.isResponseRequired === true
}

function isLockoutMessage(raw) {
  var s = String(raw || "").toLowerCase()
  return s.indexOf("left to unlock") !== -1 || s.indexOf("locked out") !== -1 || s.indexOf("account is locked") !== -1
}

function formatSupplementaryMessage(raw) {
  var msg = String(raw || "").trim()
  if (!msg) return ""
  if (isLockoutMessage(msg) && msg.indexOf("PAM faillock") === -1) {
    return "Account temporarily locked (PAM faillock) — " + msg
  }
  return msg
}

if (typeof module !== "undefined") {
  module.exports = {
    promptLooksFingerprint: promptLooksFingerprint,
    fingerprintConfiguredFromPamConfig: fingerprintConfiguredFromPamConfig,
    lidClosedFromState: lidClosedFromState,
    authorizationLabel: authorizationLabel,
    identityDisplayName: identityDisplayName,
    canSubmitResponse: canSubmitResponse,
    isLockoutMessage: isLockoutMessage,
    formatSupplementaryMessage: formatSupplementaryMessage
  }
}
