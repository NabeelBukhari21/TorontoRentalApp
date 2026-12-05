// Purrperty public pages: a guest inspector fills in a condition report.
// One row per room or item: where, what, its condition, and notes. The
// team reviews and signs it in the app. The link works once.
"use strict";

Purrperty.register("inspection", (page, { act }) => {
  const { h, field, show, message } = Purrperty;
  const kinds = { move_in: "Move-in", move_out: "Move-out", routine: "Routine", annual: "Annual", safety: "Safety", insurance: "Insurance" };
  const conditions = [["ok", "Good"], ["minor", "Minor wear"], ["major", "Needs repair"], ["hazard", "Unsafe"]];
  const where = [page.unit ? `Unit ${page.unit}` : null, page.property].filter(Boolean).join(", ");
  const rowsBox = h("div", { class: "rows" });
  const error = h("p", { class: "error", role: "alert" });

  function row(data = {}) {
    const room = h("input", { type: "text", maxlength: 80, value: data.room || "", placeholder: "Kitchen", required: true });
    const item = h("input", { type: "text", maxlength: 80, value: data.item || "", placeholder: "Counter (optional)" });
    const severity = h("select", null, ...conditions.map(([v, label]) => h("option", { value: v, selected: (data.severity || "ok") === v }, label)));
    const notes = h("textarea", { maxlength: 1000, rows: 2, placeholder: "What you see" });
    notes.value = data.notes || "";
    const remove = h("button", { type: "button", class: "secondary small" }, "Remove");
    const el = h("fieldset", { class: "panel" }, field("Room", room), field("Item", item), field("Condition", severity), field("Notes", notes), remove);
    remove.addEventListener("click", () => el.remove());
    el.read = () => ({ room: room.value.trim(), item: item.value.trim(), severity: severity.value, notes: notes.value.trim() });
    return el;
  }

  (page.rows && page.rows.length ? page.rows : [{ room: "Entrance" }, { room: "Kitchen" }, { room: "Bathroom" }, { room: "Bedroom" }])
    .forEach((r) => rowsBox.append(row(r)));

  const add = h("button", { type: "button", class: "secondary" }, "Add a room or item");
  add.addEventListener("click", () => rowsBox.append(row()));
  const name = h("input", { type: "text", maxlength: 120, autocomplete: "name", required: true });
  const summary = h("textarea", { maxlength: 4000, rows: 3 });
  const submit = h("button", { type: "button" }, "Send the report");

  submit.addEventListener("click", async () => {
    const findings = [...rowsBox.children].map((el) => el.read()).filter((r) => r.room);
    if (!name.value.trim()) { error.textContent = "Add your name."; return; }
    if (!findings.length) { error.textContent = "Add at least one room."; return; }
    if (!confirm("Send the report? You can't change it after.")) return;
    submit.disabled = true;
    try {
      await act("submit", { inspector_name: name.value.trim(), summary: summary.value.trim(), findings });
      message("Thank you", `Your report is with ${page.organization || "the team"}. They'll review and sign it.`);
    } catch (e) {
      error.textContent = e.message || "That didn't go through. Try again.";
      submit.disabled = false;
    }
  });

  show(
    h("div", { class: "panel ink" },
      h("div", { class: "banner" }, `${kinds[page.kind] || "Condition"} report`),
      h("h1", null, where || "Condition report"),
      h("p", { class: "muted" }, `For ${page.organization || "the property team"}. Note each room's condition; photos are added by the team in the app.`)),
    rowsBox,
    add,
    h("div", { class: "panel" }, field("Overall notes", summary), field("Your name", name, "Shown on the report as the inspector."), error, submit),
    h("p", { class: "muted small" }, "This link works once. Don't share it."),
  );
});
