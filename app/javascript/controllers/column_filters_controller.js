import { Controller } from "@hotwired/stimulus"

// The Owner, Area, Year, Version and Visibility filters in the Saved scenarios table header. Each tick submits the
// top-bar search form (the checkboxes belong to it), which re-renders the turbo frame. This
// controller sits on the frame element itself, which stays while its content is replaced, so it
// can reopen the same panel and refocus the same checkbox after every re-render.
export default class extends Controller {
  static targets = ["panel", "trigger"]

  connect() {
    this.closeOnClickOutside = (event) => {
      if (!event.target.closest(".column-filter")) this.close()
    }
    this.closeOnEscape = (event) => {
      if (event.key === "Escape" && this.openFilter) {
        const trigger = this.triggerTargets.find((t) => t.dataset.filter === this.openFilter)
        this.close()
        trigger?.focus()
      }
    }
    document.addEventListener("click", this.closeOnClickOutside)
    document.addEventListener("keydown", this.closeOnEscape)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnClickOutside)
    document.removeEventListener("keydown", this.closeOnEscape)
  }

  toggle(event) {
    const filter = event.currentTarget.dataset.filter
    this.openFilter = this.openFilter === filter ? null : filter
    this.sync()
  }

  close() {
    this.openFilter = null
    this.sync()
  }

  change(event) {
    this.focusId = event.target.id
    event.target.form.requestSubmit()
  }

  // One column's "Clear" (with a filter param), or "Clear filters" in the list bar (without), which
  // also empties the search so the full list comes back.
  clear(event) {
    const filter = event.params.filter
    const form = document.getElementById("scenario-search")
    const boxes = [...this.element.querySelectorAll(".column-filter-panel input[type=checkbox]")]
      .filter((box) => !filter || box.closest(".column-filter-panel").dataset.filter === filter)

    boxes.forEach((box) => { box.checked = false })
    if (!filter && form?.elements.search) form.elements.search.value = ""
    this.focusId = null
    form?.requestSubmit()
  }

  // Runs again for the new panels after each re-render.
  panelTargetConnected() {
    this.sync()
    if (this.focusId) document.getElementById(this.focusId)?.focus()
  }

  sync() {
    this.panelTargets.forEach((panel) => { panel.hidden = panel.dataset.filter !== this.openFilter })
    this.triggerTargets.forEach((trigger) => {
      trigger.setAttribute("aria-expanded", trigger.dataset.filter === this.openFilter)
    })
  }
}
