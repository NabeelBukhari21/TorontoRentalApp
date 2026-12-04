// Purrperty public pages: loads the page for the token after "#".
// The token never goes in a URL path or query, so servers never log it.
// Data from the API is only ever inserted as text, never as HTML.
"use strict";

const Purrperty = (() => {
  const renderers = {};

  /** Builds an element. Children may be strings (inserted as text) or nodes. */
  function h(tag, attrs, ...children) {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v == null || v === false) continue;
      if (k === "class") el.className = v;
      else if (k.startsWith("on") && typeof v === "function") el.addEventListener(k.slice(2), v);
      else el.setAttribute(k, v === true ? "" : String(v));
    }
    for (const c of children.flat()) {
      if (c == null || c === false) continue;
      el.append(c instanceof Node ? c : document.createTextNode(String(c)));
    }
    return el;
  }

  function token() {
    const t = (location.hash || "").slice(1);
    return /^[0-9a-f]{64}$/.test(t) ? t : null;
  }

  async function call(body) {
    const cfg = window.PURRPERTY || {};
    if (!cfg.api) throw { code: "not_configured", message: "These pages aren't switched on yet." };
    const res = await fetch(cfg.api, {
      method: "POST",
      headers: { "Content-Type": "application/json", apikey: cfg.anonKey, Authorization: `Bearer ${cfg.anonKey}` },
      body: JSON.stringify(body),
      referrerPolicy: "no-referrer",
      credentials: "omit",
    });
    const json = await res.json().catch(() => ({}));
    if (!res.ok || json.error) throw json.error || { code: "unavailable", message: "Something went wrong. Try again in a moment." };
    return json;
  }

  function show(...nodes) {
    const app = document.getElementById("app");
    // Optional sections arrive as null; replaceChildren would print "null".
    app.replaceChildren(h("p", { class: "brand" }, "Purrperty"), ...nodes.filter((n) => n != null && n !== false));
  }

  let fieldCount = 0;
  /** A label tied to its input (screen readers read it), with an optional hint. */
  function field(label, input, hint) {
    const id = input.id || `f${++fieldCount}`;
    input.id = id;
    const note = hint ? h("p", { class: "muted small", id: `${id}-hint` }, hint) : null;
    if (note) input.setAttribute("aria-describedby", note.id);
    return h("div", null, h("label", { for: id }, label), input, note);
  }

  function message(title, text) {
    show(h("div", { class: "panel" }, h("h1", null, title), h("p", { class: "muted" }, text)));
  }

  /** Where Stripe sends people back: a plain note, then back to the app. */
  const returns = {
    "rent=paid": ["Thanks!", "Your payment is on its way. A bank debit takes a few business days; the app shows it once it's done. You can close this page."],
    "rent=autopay-on": ["AutoPay is on", "Rent will be paid on its due date each month. You can turn it off any time in the app."],
    "rent=cancelled": ["Nothing was charged", "You can pay any time from the app, or by e-Transfer as usual."],
    "stripe=done": ["All set", "Your payout details are with Stripe. Head back to Purrperty to finish."],
    "stripe=refresh": ["That link expired", "Go back to Purrperty and start payout setup again."],
  };

  async function start() {
    const back = Object.keys(returns).find((k) => location.search.replace(/^\?/, "").split("&").includes(k));
    if (back && !location.hash) return message(...returns[back]);
    const t = token();
    if (!t) return message("Link not found", "This link looks incomplete. Ask whoever sent it for a new one.");
    try {
      const { kind, page } = await call({ token: t });
      const render = renderers[kind];
      if (!render) return message("Not available", "This link doesn't open anything yet.");
      render(page, { token: t, act: (action, data) => call({ token: t, action, data }) });
    } catch (e) {
      message(e.code === "link_unavailable" ? "Link unavailable" : "Can't open this", e.message || "Try again in a moment.");
    }
  }

  return { h, field, show, message, start, register: (kind, fn) => { renderers[kind] = fn; } };
})();
