// Purrperty public pages: one booked viewing, with a way to cancel it.
"use strict";

Purrperty.register("showing", (page, { act }) => {
  const { h, show, message } = Purrperty;
  const zone = { timeZone: "America/Toronto" };
  const day = new Date(page.starts_at).toLocaleDateString("en-CA", { ...zone, weekday: "long", month: "long", day: "numeric" });
  const time = (iso) => new Date(iso).toLocaleTimeString("en-CA", { ...zone, hour: "numeric", minute: "2-digit" });
  const l = page.listing || {};
  const a = l.address || {};
  const where = [a.unit ? `Unit ${a.unit}` : null, a.line1, a.city].filter(Boolean).join(", ");
  const status = { booked: "Booked", cancelled: "Cancelled", attended: "Visited", no_show: "Missed" }[page.status] || "";

  const cancel = page.can_cancel ? h("button", { type: "button", class: "secondary" }, "Cancel my viewing") : null;
  const error = h("p", { class: "error", role: "alert" });
  if (cancel) {
    cancel.addEventListener("click", async () => {
      if (!confirm("Cancel this viewing? Someone else can then book the time.")) return;
      cancel.disabled = true;
      try {
        await act("cancel", {});
        message("Cancelled", `Thanks for letting ${l.landlord || "them"} know. You can book another time from the listing.`);
      } catch (e) {
        error.textContent = e.message || "That didn't go through. Try again.";
        cancel.disabled = false;
      }
    });
  }

  show(
    h("div", { class: "panel ink" },
      h("div", { class: "banner" }, `Viewing · ${status}`),
      h("h1", null, l.title || "Viewing"),
      h("p", { class: "price" }, `${day}`),
      h("p", null, `${time(page.starts_at)} – ${time(page.ends_at)}${page.group ? " · group viewing" : ""}`),
      where ? h("p", { class: "muted" }, where) : null,
      page.visitor_note ? h("p", null, h("strong", null, "From the landlord: "), page.visitor_note) : null,
      error, cancel),
    h("p", { class: "muted small" }, `Hi ${page.name}. This page is just for you; don't share the link.`),
  );
});
