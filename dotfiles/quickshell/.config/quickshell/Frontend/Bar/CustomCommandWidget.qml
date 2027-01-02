import QtQuick
import Quickshell
import Quickshell.Io
import qs.Backend.Config
import qs.Frontend.Styles
import qs.Frontend.Ui

// Generic script-polling bar button for `type: "command"` entries in shell.json.
WidgetButton {
  id: customRoot

  required property var entry
  readonly property string moduleName: bar ? bar.entryId(entry) : ""
  readonly property var settings: bar ? bar.entrySettings(entry) : ({})
  readonly property bool surfaceSuspended: (bar && "effectsSuspended" in bar && !!bar.effectsSuspended)
    || (QsWindow.window && "effectsSuspended" in QsWindow.window && !!QsWindow.window.effectsSuspended)
  readonly property bool _timerRunning: customPollTimer.running
  property string outputText: ""
  property string outputTooltip: ""
  property bool outputActive: false

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function update(raw) {
    var data = Util.parseModuleJson(raw)
    var klass = data.class || data.alt || ""
    outputText = data.text || String(raw || "").trim()
    outputTooltip = data.tooltip || String(setting("tooltip", ""))
    outputActive = klass === "active" || (Array.isArray(klass) && klass.indexOf("active") !== -1)
  }

  text: outputText || String(setting("text", ""))
  tooltipText: outputTooltip || String(setting("tooltip", ""))
  active: outputActive
  keepSpace: setting("keepSpace", false) === true
  horizontalMargin: Number(setting("horizontalMargin", 7.5))
  verticalPadding: Number(setting("verticalPadding", 6))
  fontFamily: bar ? bar.monoFontFamily : BarStyle.monoFontFamily
  fontWeight: BarStyle.monoWeight
  fontSize: Number(setting("fontSize", BarStyle.monoFontSize))

  onPressed: function(button) {
    var command = ""
    if (button === Qt.RightButton) command = String(setting("onRightClick", ""))
    else if (button === Qt.MiddleButton) command = String(setting("onMiddleClick", ""))
    else command = String(setting("onClick", ""))
    if (command && bar) bar.run(command)
  }

  Process {
    id: customProc
    command: ["bash", "-lc", String(customRoot.setting("exec", ""))]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: customRoot.update(text) }
  }

  Timer {
    id: customPollTimer
    interval: Math.max(1, Number(customRoot.setting("interval", 5))) * 1000
    running: String(customRoot.setting("exec", "")) !== "" && !customRoot.surfaceSuspended
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!customProc.running) customProc.running = true
  }
}
