const base = "/ui/modModules/beamfindsRejoin/"
const svgSpace = "http://www.w3.org/2000/svg"

let bar = null
let parts = null

function make(tag, className, parent) {
  const node = document.createElement(tag)
  if (className) node.className = className
  if (parent) parent.appendChild(node)
  return node
}

function icon(parent) {
  const svg = document.createElementNS(svgSpace, "svg")
  svg.setAttribute("viewBox", "0 0 24 24")
  svg.setAttribute("aria-hidden", "true")
  svg.setAttribute("focusable", "false")
  for (const shape of ["M20 12a8 8 0 1 1-2.34-5.66", "M20 4v5h-5"]) {
    const path = document.createElementNS(svgSpace, "path")
    path.setAttribute("d", shape)
    path.setAttribute("fill", "none")
    path.setAttribute("stroke", "currentColor")
    path.setAttribute("stroke-width", "2")
    path.setAttribute("stroke-linecap", "round")
    path.setAttribute("stroke-linejoin", "round")
    svg.appendChild(path)
  }
  parent.appendChild(svg)
}

function answer(choice) {
  if (!parts || parts.primary.disabled || !window.bngApi) return
  if (choice === "resume") window.bngApi.engineLua('beamfindsRejoin.answer("resume")')
  if (choice === "fresh") window.bngApi.engineLua('beamfindsRejoin.answer("fresh")')
}

function build() {
  if (!document.getElementById("bfr-style")) {
    const link = make("link", null, document.head)
    link.id = "bfr-style"
    link.rel = "stylesheet"
    link.href = base + "rejoin.css"
  }
  bar = make("section", "bfr-bar", document.body)
  bar.hidden = true
  bar.setAttribute("role", "region")
  bar.setAttribute("aria-label", "BeamFinds Rejoin")
  const body = make("div", "bfr-text", bar)
  const product = make("div", "bfr-product", body)
  icon(product)
  make("span", null, product).textContent = "BeamFinds Rejoin"
  const title = make("div", "bfr-title", body)
  title.setAttribute("aria-live", "polite")
  const meta = make("div", "bfr-meta", body)
  const line = make("span", "bfr-note", meta)
  const dot = make("span", "bfr-dot", line)
  dot.setAttribute("aria-hidden", "true")
  const note = make("span", null, line)
  const chip = make("span", "bfr-chip", meta)
  const actions = make("div", "bfr-actions", bar)
  const secondary = make("button", "bfr-secondary", actions)
  secondary.type = "button"
  const primary = make("button", "bfr-primary", actions)
  primary.type = "button"
  primary.addEventListener("click", () => answer("resume"))
  secondary.addEventListener("click", () => answer("fresh"))
  parts = { title, line, dot, note, chip, actions, primary, secondary }
}

function words(value) {
  return typeof value === "string" ? value : ""
}

function colour(value) {
  if (!Array.isArray(value) || value.length !== 3) return null
  const channels = value.map((channel) => Math.max(0, Math.min(255, Math.round(Number(channel) || 0))))
  return "rgb(" + channels.join(", ") + ")"
}

function render(view) {
  if (!view || view.visible !== true) {
    if (bar) {
      bar.classList.remove("bfr-shown")
      bar.hidden = true
    }
    return
  }
  if (!bar) build()
  parts.title.textContent = words(view.title)
  parts.note.textContent = words(view.meta)
  parts.chip.textContent = words(view.chip)
  parts.chip.hidden = !parts.chip.textContent
  const fill = colour(view.dot)
  parts.dot.hidden = !fill
  parts.dot.style.backgroundColor = fill || ""
  parts.line.hidden = !fill && !parts.note.textContent
  for (const [button, label] of [[parts.primary, view.primary], [parts.secondary, view.secondary]]) {
    button.textContent = words(label)
    button.hidden = !button.textContent
    button.disabled = view.busy === true
  }
  parts.actions.hidden = parts.primary.hidden && parts.secondary.hidden
  bar.classList.toggle("bfr-busy", view.busy === true)
  bar.lang = ["de", "fr", "nl"].includes(view.lang) ? view.lang : "en"
  if (bar.hidden) {
    bar.hidden = false
    requestAnimationFrame(() => bar.classList.add("bfr-shown"))
  }
}

let listening = false

function listen() {
  const events = window.vueEventBus
  if (!events || typeof events.on !== "function") {
    console.log("BeamFinds Rejoin bar loaded, waiting for Angular")
    return
  }
  events.on("BeamFindsRejoinBar", render)
  listening = true
  console.log("BeamFinds Rejoin bar loaded")
}

export function ready() {
  if (listening && window.bngApi) window.bngApi.engineLua("if beamfindsRejoin then beamfindsRejoin.uiReady() end")
}

listen()
ready()

export default window.angular && window.angular.module("beamfindsRejoin", []).run(["$rootScope", function ($rootScope) {
  if (listening) return
  $rootScope.$on("BeamFindsRejoinBar", function (event, view) {
    render(view)
  })
  listening = true
  ready()
}])
