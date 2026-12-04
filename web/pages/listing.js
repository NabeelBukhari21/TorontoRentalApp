// Purrperty public pages: a rental listing.
"use strict";

Purrperty.register("listing", (page, { act }) => {
  const { h, show, message } = Purrperty;
  if (page.status === "leased") {
    return show(h("div", { class: "panel" }, h("h1", null, page.title), h("p", { class: "muted" }, "This home has been rented. Thanks for looking!")));
  }
  const money = (n) => Number(n).toLocaleString("en-CA", { style: "currency", currency: "CAD", maximumFractionDigits: 0 });
  const a = page.address || {};
  const where = [a.unit ? `Unit ${a.unit}` : null, a.line1, a.neighbourhood, a.city].filter(Boolean).join(" · ");
  const beds = page.bedrooms === 0 ? "Studio" : `${page.bedrooms} bed`;
  const facts = [beds, `${page.bathrooms} bath`, page.square_feet ? `${page.square_feet} sq ft` : null,
    page.available_on ? `Available ${new Date(page.available_on + "T12:00:00").toLocaleDateString("en-CA", { month: "short", day: "numeric", year: "numeric" })}` : "Available now"]
    .filter(Boolean);

  const photos = (page.photos || []).map((p) =>
    h("figure", { class: "photo" }, h("img", { src: p.url, alt: p.caption || "Photo of the home", loading: "lazy" }),
      p.caption ? h("figcaption", { class: "muted" }, p.caption) : null));

  const list = (title, items) => items && items.length
    ? h("div", { class: "panel" }, h("div", { class: "banner" }, title), ...items.map((i) => h("span", { class: "chip" }, i)))
    : null;

  show(
    h("h1", null, page.title),
    h("p", { class: "muted" }, where),
    h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Rent"),
      h("p", { class: "price" }, money(page.rent), h("span", { class: "muted" }, " / month")),
      ...facts.map((f) => h("span", { class: "chip gold" }, f))),
    photos.length ? h("div", { class: "photos" }, ...photos) : null,
    page.description ? h("div", { class: "panel" }, ...page.description.split(/\n{2,}/).map((para) => h("p", null, para))) : null,
    list("Features", page.features),
    list("Included in rent", page.utilities_included),
    page.parking ? h("div", { class: "panel" }, h("div", { class: "banner" }, "Parking"), h("p", null, page.parking)) : null,
    page.pets_note ? h("div", { class: "panel" }, h("div", { class: "banner" }, "Pets"), h("p", null, page.pets_note)) : null,
    bookingForm(),
    applyForm(),
    inquiryForm(),
    h("p", { class: "muted small" }, `Listed by ${page.landlord}. In Ontario, everyone has the right to equal treatment in housing under the Human Rights Code.`),
  );

  // ── Book a viewing ───────────────────────────────────────────────────────
  function bookingForm() {
    const times = page.showings || [];
    if (!times.length) return null;
    const zone = { timeZone: "America/Toronto" };
    const day = (iso) => new Date(iso).toLocaleDateString("en-CA", { ...zone, weekday: "short", month: "short", day: "numeric" });
    const time = (iso) => new Date(iso).toLocaleTimeString("en-CA", { ...zone, hour: "numeric", minute: "2-digit" });
    let chosen = null;
    const buttons = times.map((t) => {
      const b = h("button", { type: "button", class: "slot", "aria-pressed": "false" },
        h("span", null, `${day(t.starts_at)} · ${time(t.starts_at)}–${time(t.ends_at)}`),
        h("span", { class: "muted small" }, t.group ? `Group viewing · ${t.seats_left} left` : "Just you"));
      b.addEventListener("click", () => {
        chosen = t.id;
        buttons.forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      });
      return b;
    });
    const field = (label, input) => Purrperty.field(label, input);
    const name = h("input", { type: "text", autocomplete: "name", maxlength: 120 });
    const email = h("input", { type: "email", autocomplete: "email", maxlength: 200 });
    const phone = h("input", { type: "tel", autocomplete: "tel", maxlength: 20 });
    const honeypot = h("input", { type: "text", name: "website", tabindex: "-1", autocomplete: "off", class: "trap", "aria-hidden": "true" });
    const consent = h("input", { type: "checkbox" });
    const error = h("p", { class: "error", role: "alert" });
    const send = h("button", { type: "button" }, "Book this time");

    send.addEventListener("click", async () => {
      error.textContent = "";
      if (!chosen) { error.textContent = "Pick a time first."; return; }
      send.disabled = true;
      try {
        const { result } = await act("book", {
          slot_id: chosen, name: name.value.trim(), email: email.value.trim(), phone: phone.value.trim(),
          website: honeypot.value, consent: consent.checked,
        });
        if (!result || !result.manage_token) return message("Booked!", "See you then.");
        const link = `${location.origin}${location.pathname}#${result.manage_token}`;
        show(h("div", { class: "panel ink" },
          h("div", { class: "banner" }, "Booked"),
          h("h1", null, `${day(result.starts_at)}, ${time(result.starts_at)}`),
          h("p", null, `${page.landlord} will see you at ${where || "the home"}.`),
          h("p", { class: "muted" }, "Keep this link to cancel if your plans change:"),
          h("a", { class: "button", href: link }, "My booking")));
      } catch (e) {
        error.textContent = e.message || "That didn't book. Try again.";
        send.disabled = false;
      }
    });

    return h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Book a viewing"),
      h("div", { class: "slots" }, ...buttons),
      field("Your name", name), field("Email", email), field("Phone", phone), honeypot,
      h("label", { class: "check" }, consent, "I agree to share my contact details with the landlord for this viewing."),
      error, send);
  }

  // ── Apply ────────────────────────────────────────────────────────────────
  // Starts an application and opens it. The full form is on its own page,
  // with a private link they can come back to.
  function applyForm() {
    if (!page.accepts_applications) return null;
    const field = (label, input) => Purrperty.field(label, input);
    const name = h("input", { type: "text", autocomplete: "name", maxlength: 120 });
    const email = h("input", { type: "email", autocomplete: "email", maxlength: 200 });
    const phone = h("input", { type: "tel", autocomplete: "tel", maxlength: 20 });
    const honeypot = h("input", { type: "text", name: "website", tabindex: "-1", autocomplete: "off", class: "trap", "aria-hidden": "true" });
    const consent = h("input", { type: "checkbox" });
    const error = h("p", { class: "error", role: "alert" });
    const start = h("button", { type: "button" }, "Start my application");
    start.addEventListener("click", async () => {
      error.textContent = "";
      start.disabled = true;
      try {
        const { result } = await act("apply", {
          name: name.value.trim(), email: email.value.trim(), phone: phone.value.trim(),
          website: honeypot.value, consent: consent.checked,
        });
        if (!result || !result.token) return message("Thanks!", "We'll be in touch.");
        // Their own page, with a link to keep.
        location.hash = result.token;
      } catch (e) {
        error.textContent = e.message || "That didn't start. Try again.";
        start.disabled = false;
      }
    });
    return h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Apply"),
      h("p", { class: "muted small" }, "The next page is your application, with its own private link: bookmark it to come back. Everyone gets the same questions."),
      field("Your name", name), field("Email", email), field("Phone (optional)", phone), honeypot,
      h("label", { class: "check" }, consent, "I agree to share my application with the landlord."),
      error, start);
  }

  // ── Ask about this home ──────────────────────────────────────────────────
  // The same questions for everyone. Nothing about age, family, origin,
  // religion, disability or where income comes from.
  function inquiryForm() {
    const field = (label, input) => Purrperty.field(label, input);
    const name = h("input", { type: "text", autocomplete: "name", maxlength: 120 });
    const email = h("input", { type: "email", autocomplete: "email", maxlength: 200 });
    const phone = h("input", { type: "tel", autocomplete: "tel", maxlength: 20 });
    const moveIn = h("input", { type: "date" });
    const occupants = h("input", { type: "number", min: 1, max: 20, inputmode: "numeric" });
    const pets = h("select", null, h("option", { value: "" }, "Choose"), h("option", { value: "true" }, "Yes"), h("option", { value: "false" }, "No"));
    const petsDetail = h("input", { type: "text", maxlength: 200, placeholder: "e.g. one cat" });
    const smokes = h("select", null, h("option", { value: "" }, "Choose"), h("option", { value: "false" }, "No"), h("option", { value: "true" }, "Yes"));
    const income = h("select", null,
      h("option", { value: "" }, "Skip"), h("option", { value: "under_3k" }, "Under $3,000"),
      h("option", { value: "3k_5k" }, "$3,000 to $5,000"), h("option", { value: "5k_8k" }, "$5,000 to $8,000"),
      h("option", { value: "over_8k" }, "Over $8,000"), h("option", { value: "prefer_not" }, "Prefer not to say"));
    const note = h("textarea", { rows: 3, maxlength: 2000, placeholder: "Anything you'd like to ask or add" });
    const honeypot = h("input", { type: "text", name: "website", tabindex: "-1", autocomplete: "off", class: "trap", "aria-hidden": "true" });
    const consent = h("input", { type: "checkbox" });
    const error = h("p", { class: "error", role: "alert" });
    const send = h("button", { type: "button" }, "Send");
    const bool = (s) => s.value === "" ? null : s.value === "true";

    send.addEventListener("click", async () => {
      error.textContent = "";
      send.disabled = true;
      try {
        const result = await act("inquire", {
          name: name.value.trim(), email: email.value.trim(), phone: phone.value.trim(),
          move_in_on: moveIn.value || null, occupants: occupants.value ? Number(occupants.value) : null,
          has_pets: bool(pets), pets_detail: petsDetail.value.trim(), smokes: bool(smokes),
          income_range: income.value || null, message: note.value.trim(),
          website: honeypot.value, consent: consent.checked,
        });
        message("Sent!", result && result.result && result.result.duplicate
          ? "You already asked today, so the landlord has your details. They'll get back to you."
          : `${page.landlord} has your message and will get back to you.`);
      } catch (e) {
        error.textContent = e.message || "That didn't send. Try again.";
        send.disabled = false;
      }
    });

    return h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Ask about this home"),
      field("Your name", name), field("Email", email), field("Phone", phone),
      field("When would you like to move in?", moveIn),
      field("How many people will live here?", occupants),
      field("Any pets?", pets), field("If so, what?", petsDetail),
      field("Does anyone smoke?", smokes),
      field("Household income each month (optional)", income),
      field("Message", note), honeypot,
      h("label", { class: "check" }, consent, "I agree to share these answers with the landlord so they can reply."),
      error, send);
  }
});
