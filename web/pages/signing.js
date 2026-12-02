// Purrperty public pages: signing a document from a link.
// Read the PDF, agree to sign electronically, type your name, draw your
// signature. All checks happen on the server; this page only collects.
"use strict";

Purrperty.register("signing", (page, { act }) => {
  const { h, show, message } = Purrperty;
  const role = { landlord: "Landlord", tenant: "Tenant", guarantor: "Guarantor", witness: "Witness", other: "Signer" };

  const signers = h("div", { class: "panel" },
    h("div", { class: "banner" }, "Signers, in order"),
    ...(page.signers || []).map((s) =>
      h("p", { class: "signer-row" }, `${s.name} (${role[s.role] || "Signer"})`,
        h("span", { class: s.status === "signed" ? "chip gold" : "chip" },
          s.status === "signed" ? "Signed" : s.status === "declined" ? "Declined" : "Waiting"))));

  const doc = page.sealed_url || page.document_url;
  const header = [
    h("h1", null, page.title),
    h("p", { class: "muted" }, `From ${page.organization}`),
    page.message ? h("div", { class: "panel" }, h("p", null, page.message)) : null,
    doc ? h("p", null, h("a", { href: doc, target: "_blank", rel: "noopener noreferrer", class: "button" },
      page.sealed_url ? "Open the signed copy (PDF)" : "Read the document (PDF)")) : null,
  ];

  if (page.status === "completed" || page.status === "signed") {
    return show(...header, h("div", { class: "panel" }, h("h2", null, "Everyone has signed."),
      h("p", { class: "muted" }, "A sealed copy with the signatures and its history is kept with the document.")), signers);
  }
  if (page.status === "declined") {
    return show(...header, h("div", { class: "panel" }, h("h2", null, "This was declined."),
      h("p", { class: "muted" }, "Whoever sent it has been told.")), signers);
  }
  if (page.signer.status === "signed") {
    return show(...header, h("div", { class: "panel" }, h("h2", null, "You've signed. Thank you!"),
      h("p", { class: "muted" }, "You'll be able to open the signed copy here once everyone has signed.")), signers);
  }
  if (!page.your_turn) {
    return show(...header, h("div", { class: "panel" }, h("h2", null, "Not your turn yet"),
      h("p", { class: "muted" }, "Someone before you still has to sign. Come back to this link later.")), signers);
  }

  // ── Signature pad ────────────────────────────────────────────────────────
  const canvas = h("canvas", { width: 600, height: 200, class: "sigpad", "aria-label": "Draw your signature here" });
  const ctx = canvas.getContext("2d");
  ctx.lineWidth = 3; ctx.lineCap = "round"; ctx.lineJoin = "round"; ctx.strokeStyle = "#000";
  let drawing = false, drawn = false;
  const point = (e) => {
    const r = canvas.getBoundingClientRect();
    return [(e.clientX - r.left) * canvas.width / r.width, (e.clientY - r.top) * canvas.height / r.height];
  };
  canvas.addEventListener("pointerdown", (e) => { drawing = true; canvas.setPointerCapture(e.pointerId); ctx.beginPath(); ctx.moveTo(...point(e)); });
  canvas.addEventListener("pointermove", (e) => { if (!drawing) return; ctx.lineTo(...point(e)); ctx.stroke(); drawn = true; update(); });
  canvas.addEventListener("pointerup", () => { drawing = false; });
  const clear = h("button", { type: "button", class: "secondary",
    onclick: () => { ctx.clearRect(0, 0, canvas.width, canvas.height); drawn = false; update(); } }, "Clear");

  const name = h("input", { type: "text", autocomplete: "name", maxlength: 120, value: page.signer.name, oninput: () => update() });
  const consent = h("input", { type: "checkbox", onchange: () => update() });
  const error = h("p", { class: "error", role: "alert" });
  const sign = h("button", { type: "button", disabled: true }, "Sign");

  function update() { sign.disabled = !(drawn && consent.checked && name.value.trim().length > 0); }

  sign.addEventListener("click", async () => {
    sign.disabled = true; error.textContent = "";
    // White background, so the PNG isn't transparent.
    const out = document.createElement("canvas"); out.width = canvas.width; out.height = canvas.height;
    const o = out.getContext("2d"); o.fillStyle = "#fff"; o.fillRect(0, 0, out.width, out.height); o.drawImage(canvas, 0, 0);
    const png = out.toDataURL("image/png").split(",")[1];
    try {
      await act("sign", { typed_name: name.value.trim(), signature_png: png, consent: true });
      message("Signed. Thank you!", "Everyone involved can see it's signed. Once all signers are done, a sealed copy is kept with its full history.");
    } catch (e) {
      error.textContent = e.message || "That didn't go through. Try again."; update();
    }
  });

  const decline = h("button", { type: "button", class: "secondary",
    onclick: async () => {
      const reason = prompt("Why are you declining? (optional)") ?? null;
      if (reason === null) return;
      try { await act("decline", { reason }); message("Declined", "Whoever sent it has been told."); }
      catch (e) { error.textContent = e.message || "That didn't go through."; }
    } }, "Decline to sign");

  show(...header, signers,
    h("div", { class: "panel ink" },
      h("div", { class: "banner" }, `Sign as ${role[page.signer.role] || "signer"}`),
      h("label", { for: "name" }, "Full name"), name,
      h("label", null, "Signature"), canvas, clear,
      h("label", { class: "check" },
        consent, "I agree to sign this document electronically, and that my electronic signature is as valid as one on paper."),
      error, sign, decline));
});
