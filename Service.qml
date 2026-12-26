import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "logic/Settings.js" as Settings
import "logic/Paths.js" as Paths
import "logic/Commands.js" as Commands
import "logic/Teardown.js" as Teardown
import "lib/service" as Shared

Item {
  id: root

  property var shell: null
  property var compositor: Hyprland
  property var settings: Settings.normalize({})
  property var lastGeometry: null
  property string geometryError: ""
  property string bindingsError: ""
  property string bindingLabel: "..."
  property bool bindingRerunPending: false
  property bool persistPending: false
  property bool persisting: false
  property bool tearingDown: false
  property bool ready: false
  property int revision: 0

  readonly property string pluginId: "io.github.ilyazar.cliamp"
  readonly property string managedClass: "org.omarchy.cliamp.quake"
  readonly property string pluginDir: Paths.localPath(Qt.resolvedUrl("."))
  readonly property string epoch: Date.now() + "-" + Math.random()
  readonly property string lastError: [geometryError, bindingsError]
    .filter(Boolean).join("\n")
  readonly property string teardownCommand: Teardown.command()

  function dispatch(method, args) {
    if (!tearingDown)
      compositor.dispatch(Commands.call(pluginDir + "lib/client.lua", method, args))
  }

  function geometryArgs() {
    return [epoch, revision, settings.edge, settings.placement,
      settings.windowWidth, settings.windowHeight,
      settings.dimBackground ? 1 : 0, settings.keepOpen ? 1 : 0]
  }

  function receiveSettings(entry) {
    if (persistPending || persisting || tearingDown) return
    if (!entry || (entry.edge === undefined && entry.placement === undefined
        && entry.windowWidth === undefined && entry.windowHeight === undefined
        && entry.dimBackground === undefined
        && entry.keepOpen === undefined))
      return
    const next = Settings.normalize(entry)
    if (JSON.stringify(next) === JSON.stringify(settings)) return
    settings = next
    revision++
    if (ready) dispatch("configure", geometryArgs())
  }

  function setSetting(name, value) {
    let next = Object.assign({}, settings)
    next[name] = value
    next = Settings.normalize(next)
    if (JSON.stringify(next) === JSON.stringify(settings)) return
    settings = next
    revision++
    if (ready) dispatch("configure", geometryArgs())
    persistPending = true
    saveTimer.restart()
  }

  function persistSettings() {
    saveTimer.stop()
    if (!persistPending || !shell) return
    persistPending = false
    persisting = true
    try {
      shell.updateEntryInline(pluginId, Object.assign({id: pluginId}, settings))
    } finally {
      persisting = false
    }
  }

  function install(reloaded) {
    if (!shell || tearingDown) return
    const args = geometryArgs()
    args.splice(1, 0, pluginDir + "scripts/launch_cliamp.sh")
    args.push(reloaded ? 1 : 0)
    dispatch("install", args)
    ready = true
    syncBindings()
  }

  function contextFor(screen) {
    const monitor = compositor.monitorFor(screen)
    return monitor && monitor.activeWorkspace
      ? {monitor: monitor.name, workspace: monitor.activeWorkspace.id} : null
  }

  function togglePlayer(context) {
    if (ready && context) dispatch("toggle", [context.monitor, context.workspace])
  }

  function launchKeybindings(script) {
    if (ready) dispatch("hide", [])
    Qt.callLater(function() { Quickshell.execDetached(["bash", script]) })
  }

  function acceptGeometry(data) {
    if (tearingDown) return
    const fields = data.split(",")
    if (fields[0] !== "cliamp" || fields[1] !== epoch
        || Number(fields[2]) !== revision) return
    if (fields[3] === "error") {
      geometryError = fields.slice(4).join(",")
      return
    }
    geometryError = ""
    if (fields[3] === "absent") {
      lastGeometry = null
      return
    }
    const values = fields.slice(4).map(Number)
    if (fields[3] !== "geometry" || values.length !== 2
        || !values.every(Number.isFinite)) {
      geometryError = "Invalid CLIamp geometry result"
      return
    }
    lastGeometry = {
      requested: {width: settings.windowWidth, height: settings.windowHeight},
      actual: {width: values[0], height: values[1]}
    }
  }

  function syncBindings() {
    if (tearingDown) return
    if (bindingProcess.running) bindingRerunPending = true
    else bindingProcess.running = true
  }

  function acceptBindingResult(exitCode, output, errorOutput) {
    if (tearingDown) return
    try {
      if (exitCode !== 0)
        throw new Error(errorOutput.trim() || "CLIamp binding sync failed")
      const labels = JSON.parse(output)
      if (!Array.isArray(labels) || !labels.every(function(label) {
        return typeof label === "string"
      })) throw new Error("Invalid CLIamp binding result")
      bindingLabel = labels.length ? labels.join(" / ") : "Unbound"
      bindingsError = ""
    } catch (error) {
      bindingLabel = "Unavailable"
      bindingsError = error.message
    }
    if (bindingRerunPending) {
      bindingRerunPending = false
      Qt.callLater(syncBindings)
    }
  }

  function teardown() {
    if (tearingDown) return
    persistSettings()
    dispatch("stop", [epoch])
    tearingDown = true
    if (Shared.SharedService.instance === root)
      Shared.SharedService.instance = null
    if (bindingProcess.running) bindingProcess.running = false
    Quickshell.execDetached(["bash", "-c", teardownCommand, "cliamp-teardown",
      pluginDir, pluginId, managedClass, "100", "0.05", "10", "0.1"])
  }

  onShellChanged: if (shell) {
    receiveSettings(Settings.findEntry(shell.barConfig, pluginId))
    install(false)
  }

  Connections {
    target: root.compositor
    function onRawEvent(event) {
      if (event.name === "custom") root.acceptGeometry(event.data)
      else if (event.name === "configreloaded") root.install(true)
    }
  }

  Timer {
    id: saveTimer
    interval: 250
    onTriggered: root.persistSettings()
  }

  Process {
    id: bindingProcess
    command: ["bash", root.pluginDir + "scripts/sync_bindings.sh"]
    stdout: StdioCollector { id: bindingOutput; waitForEnd: true }
    stderr: StdioCollector { id: bindingError; waitForEnd: true }
    onExited: function(exitCode) {
      root.acceptBindingResult(exitCode, bindingOutput.text, bindingError.text)
    }
  }

  Component.onCompleted: Shared.SharedService.instance = root
  Component.onDestruction: root.teardown()
}
