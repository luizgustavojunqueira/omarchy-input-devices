.pragma library

// Presentation logic for the Input Devices panel. Kept out of Panel.qml so the
// grouping and labelling rules are readable on their own — the QML side only
// binds to what these return.

var KIND_ICONS = {
  keyboard: "󰌌",
  combo: "󰌌",
  touchpad: "󰟸",
  mouse: "󰍽",
  unknown: "󰘥"
}

var BUS_ICONS = {
  usb: "",
  bluetooth: "󰂯",
  internal: "󰌢",
  system: "󰌢",
  virtual: "󰒓",
  unknown: ""
}

var KIND_LABELS = {
  keyboard: "Keyboard",
  combo: "Keyboard + pointer",
  touchpad: "Touchpad",
  mouse: "Mouse",
  unknown: "Input device"
}

function kindIcon(device) {
  return KIND_ICONS[device.kind] || KIND_ICONS.unknown
}

function busIcon(device) {
  return BUS_ICONS[device.bus] || BUS_ICONS.unknown
}

// Kernel names come straight from the hardware and are not shy about
// repetition: "Keychron  Keychron Link  Keyboard", "PIXA3848:00 093A:3848
// Touchpad". Squeeze the doubled words and the controller ids so the row reads
// like the thing sitting on the desk.
function displayName(device) {
  var raw = String(device.label || device.id || "").trim().replace(/\s+/g, " ")
  // "PIXA3848:00 093A:3848 Touchpad" -> "PIXA3848 Touchpad". The bus/product
  // ids identify nothing a person recognises; the vendor token does.
  raw = raw.replace(/^([A-Za-z0-9]+):[0-9A-Fa-f]{2}\s+[0-9A-Fa-f]{4}:[0-9A-Fa-f]{4}\b/, "$1")
  // Collapse an immediately repeated word ("Keychron Keychron Link").
  raw = raw.replace(/\b(\w+)\s+\1\b/gi, "$1")
  if (!raw.length) raw = String(device.id || "")
  // A receiver publishes several interfaces under one name — three rows all
  // reading "Keychron Link" name nothing. The backend already numbered them to
  // keep their ids distinct; surface that number rather than invent one.
  var dup = /-(\d+)$/.exec(String(device.id || ""))
  return dup ? raw + " (" + dup[1] + ")" : raw
}

// Second line of a row: where it plugs in and what it is. A blocked switch
// spends the line explaining itself instead — that is the more useful fact.
function subtitle(device) {
  if (device.blocks) return device.blocks
  var parts = []
  if (device.busLabel && device.busLabel !== "Unknown") parts.push(device.busLabel)
  parts.push(KIND_LABELS[device.kind] || KIND_LABELS.unknown)
  return parts.join(" · ")
}

// A grab takes the kernel device away, and one kernel device can serve both a
// keyboard and a pointer. Saying so on the row is the only honest way to offer
// the switch — you cannot keep half of it.
function warning(device) {
  if (device.kind !== "combo" || device.blocks) return ""
  return "Also switches off its pointer half"
}

// Groups in the order a person scans them. Combo devices get their own so a
// gaming mouse never has to masquerade as a keyboard, and the system pile stays
// folded away: nobody came here to switch off their power button.
function groups(devices, showSystem) {
  var list = devices || []
  var buckets = { keyboard: [], combo: [], pointer: [], system: [] }

  for (var i = 0; i < list.length; i++) {
    var device = list[i]
    if (device.system) buckets.system.push(device)
    else if (device.kind === "combo") buckets.combo.push(device)
    else if (device.kind === "keyboard") buckets.keyboard.push(device)
    else buckets.pointer.push(device)
  }

  var out = []
  if (buckets.keyboard.length) out.push({ title: "KEYBOARDS", devices: buckets.keyboard })
  if (buckets.combo.length) out.push({ title: "KEYBOARD + POINTER", devices: buckets.combo })
  if (buckets.pointer.length) out.push({ title: "POINTERS", devices: buckets.pointer })
  if (showSystem && buckets.system.length)
    out.push({ title: "SYSTEM & VIRTUAL", devices: buckets.system })
  return out
}

function systemCount(devices) {
  var n = 0
  for (var i = 0; i < (devices || []).length; i++) if (devices[i].system) n++
  return n
}

// Rows in visual order, so the keyboard cursor walks what the eye walks.
function flatten(groupList) {
  var out = []
  for (var i = 0; i < groupList.length; i++)
    for (var j = 0; j < groupList[i].devices.length; j++)
      out.push(groupList[i].devices[j])
  return out
}

function disabledCount(devices) {
  var n = 0
  for (var i = 0; i < (devices || []).length; i++) if (!devices[i].enabled) n++
  return n
}

// Headline for the hero. Counts only the devices the user can see, so the
// number matches the switches below it.
function summary(devices, showSystem) {
  var visible = (devices || []).filter(function (d) { return showSystem || !d.system })
  if (!visible.length) return "No devices found"
  var off = disabledCount(visible)
  if (off === 0) return visible.length + " devices, all enabled"
  return off + " of " + visible.length + " switched off"
}

// Why a switch is inert, or "" when it is live. The backend decides this — it
// is the thing that will refuse — and the panel only renders the verdict.
function blockedReason(device) {
  return device.blocks || ""
}
