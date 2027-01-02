pragma Singleton
import QtQuick
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import HyprVibeLauncher
import qs.Backend.Config
import "../Models/AudioModel.js" as Model

// Event-driven PipeWire + MPRIS + C++ libpulse audio service (zero shell/pactl subprocesses).
QtObject {
  id: root

  signal modelsRefreshed()

  readonly property int activeConsumers: _consumer.count
  readonly property bool panelOpen: _consumer.open

  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var mprisPlayers: root.panelOpen && Mpris.players ? Mpris.players.values : []

  readonly property var candidateSinks: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isSink && !n.isStream) list.push(n)
    }
    return list
  }

  readonly property var candidateSources: {
    if (!root.panelOpen) return []
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && !n.isSink && !n.isStream && isAudioSource(n)) {
        if ((n.name || "") === "quickshell") continue
        list.push(n)
      }
    }
    return list
  }

  readonly property var candidateStreams: {
    if (!root.panelOpen) return []
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || !n.isStream || !isPlaybackStream(n)) continue
      if (String(n.name || "").indexOf("hyprvibe_speaker_tuning") === 0) continue
      list.push(n)
    }
    return list
  }

  readonly property var sinkAvailability: SystemCore.audioSinkAvailability || ({})
  readonly property bool sinkAvailabilityLoaded: Object.keys(sinkAvailability).length > 0
  readonly property string volumeSinkName: SystemCore.audioVolumeSink || ""

  readonly property var audioSinks: {
    if (!root.panelOpen) return []
    var list = []
    for (var i = 0; i < candidateSinks.length; i++)
      if (sinkAvailable(candidateSinks[i])) list.push(candidateSinks[i])
    if (sink && list.indexOf(sink) < 0) list.unshift(sink)
    return list
  }

  readonly property var audioSources: {
    if (!root.panelOpen) return []
    var list = candidateSources.slice()
    if (source && list.indexOf(source) < 0) list.unshift(source)
    return list
  }

  readonly property var audioStreams: {
    if (!root.panelOpen) return []
    var list = []
    for (var i = 0; i < candidateStreams.length; i++)
      if (candidateStreams[i].audio) list.push(candidateStreams[i])
    return list
  }

  property var displayAudioSinks: []
  property var displayAudioSources: []
  property var displayAudioStreams: []
  property int _streamDragDepth: 0
  property bool _refreshPendingAfterDrag: false

  readonly property var volumeSink: {
    if (volumeSinkName === "" || !sink) return sink
    if (volumeSinkName === String(sink.name)) return sink
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isSink && !n.isStream && String(n.name) === volumeSinkName && n.audio)
        return n
    }
    return sink
  }

  onSinkChanged: {
    SystemCore.refreshAudioState()
    scheduleDisplayAudioModelRefresh()
  }
  onSourceChanged: scheduleDisplayAudioModelRefresh()
  onAudioSinksChanged: scheduleDisplayAudioModelRefresh()
  onAudioSourcesChanged: scheduleDisplayAudioModelRefresh()
  onAudioStreamsChanged: scheduleDisplayAudioModelRefresh()

  readonly property real outputVolume: volumeSink && volumeSink.audio ? volumeSink.audio.volume : 0
  readonly property bool outputMuted: volumeSink && volumeSink.audio ? volumeSink.audio.muted : false
  readonly property real inputVolume: source && source.audio ? source.audio.volume : 0
  readonly property bool inputMuted: source && source.audio ? source.audio.muted : false

  readonly property bool hasOutput: !!(volumeSink && volumeSink.audio)
  readonly property bool hasInput: !!(source && source.audio)
  readonly property bool anyAudible: (hasOutput && !outputMuted) || (hasInput && !inputMuted)
  readonly property string toggleHint: anyAudible ? "Mute" : "Unmute"

  function acquireConsumer() { _consumer.acquire() }
  function releaseConsumer() { _consumer.release() }

  property PanelConsumer _consumer: PanelConsumer {
    onAcquired: {
      SystemCore.refreshAudioState()
      root.refreshDisplayAudioModels()
    }
    onReleasedAll: root.clearDisplayAudioModels()
  }

  function beginStreamDrag() { _streamDragDepth++ }

  function endStreamDrag() {
    if (_streamDragDepth > 0) _streamDragDepth--
    if (_streamDragDepth === 0 && _refreshPendingAfterDrag) {
      _refreshPendingAfterDrag = false
      scheduleDisplayAudioModelRefresh()
    }
  }

  function refreshDisplayAudioModels() {
    if (!panelOpen) return
    if (_streamDragDepth > 0) {
      _refreshPendingAfterDrag = true
      return
    }
    var defaultSinkId = Pipewire.preferredDefaultAudioSink
      ? Pipewire.preferredDefaultAudioSink.id
      : (sink ? sink.id : null)
    var defaultSourceId = Pipewire.preferredDefaultAudioSource
      ? Pipewire.preferredDefaultAudioSource.id
      : (source ? source.id : null)
    displayAudioSinks = Model.listSnapshot(audioSinks, defaultSinkId)
    displayAudioSources = Model.listSnapshot(audioSources, defaultSourceId)
    displayAudioStreams = Model.streamListSnapshot(audioStreams, mprisPlayers)
    modelsRefreshed()
  }

  function scheduleDisplayAudioModelRefresh() {
    if (!panelOpen) return
    audioModelRefreshTimer.restart()
  }

  function clearDisplayAudioModels() {
    audioModelRefreshTimer.stop()
    _streamDragDepth = 0
    _refreshPendingAfterDrag = false
    displayAudioSinks = []
    displayAudioSources = []
    displayAudioStreams = []
  }

  function isPlaybackStream(node) { return Model.isPlaybackStream(node) }
  function isAudioSource(node) { return Model.isAudioSource(node) }
  function isHeadphones(node) { return Model.isHeadphones(node) }

  function outputIcon(volume) {
    if (!sink || !sink.audio) return ""
    if (isHeadphones(sink)) return "󰋋"
    if (outputMuted) return ""
    var v = volume === undefined ? outputVolume : volume
    if (v >= 0.67) return ""
    if (v >= 0.34) return ""
    if (v > 0) return ""
    return ""
  }

  function setOutputVolume(v) {
    if (!volumeSink || !volumeSink.audio) return outputVolume
    var volume = Math.max(0, Math.min(1, v))
    volumeSink.audio.volume = volume
    return volume
  }

  function setInputVolume(v) {
    if (!source || !source.audio) return
    source.audio.volume = Math.max(0, Math.min(1, v))
  }

  function toggleOutputMute() {
    if (volumeSink && volumeSink.audio) volumeSink.audio.muted = !volumeSink.audio.muted
  }

  function toggleInputMute() {
    if (source && source.audio) source.audio.muted = !source.audio.muted
  }

  function toggleAllMuted() {
    var mute = anyAudible
    if (hasOutput) volumeSink.audio.muted = mute
    if (hasInput) source.audio.muted = mute
  }

  function nodeById(id) {
    if (id === undefined || id === null) return null
    var list = nodes || []
    for (var i = 0; i < list.length; i++) {
      var n = list[i]
      if (n && n.id === id) return n
    }
    return null
  }

  function setDefaultSink(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSink = node
    if (node.name) SystemCore.setDefaultAudioSink(String(node.name))
  }

  function setDefaultSinkById(id) {
    var node = nodeById(id)
    if (node) setDefaultSink(node)
  }

  function setDefaultSource(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSource = node
    if (node.name) SystemCore.setDefaultAudioSource(String(node.name))
  }

  function setDefaultSourceById(id) {
    var node = nodeById(id)
    if (node) setDefaultSource(node)
  }

  function setNodeVolumeById(id, v) {
    var node = nodeById(id)
    if (!node || !node.audio) return
    node.audio.volume = Math.max(0, Math.min(1.5, v))
    if (_streamDragDepth > 0) _refreshPendingAfterDrag = true
    else refreshDisplayAudioModels()
  }

  function toggleNodeMuteById(id) {
    var node = nodeById(id)
    if (!node || !node.audio) return
    node.audio.muted = !node.audio.muted
    refreshDisplayAudioModels()
  }

  function sinkAvailable(node) {
    if (!node || !node.name || !sinkAvailabilityLoaded) return true
    return sinkAvailability[String(node.name)] !== false
  }

  property PwObjectTracker sinkTracker: PwObjectTracker { objects: root.candidateSinks }
  property PwObjectTracker sourceTracker: PwObjectTracker { objects: root.panelOpen ? root.candidateSources : [] }
  property PwObjectTracker streamTracker: PwObjectTracker { objects: root.panelOpen ? root.audioStreams : [] }

  property Timer audioModelRefreshTimer: Timer {
    id: audioModelRefreshTimer
    interval: 75
    repeat: false
    onTriggered: root.refreshDisplayAudioModels()
  }
}
