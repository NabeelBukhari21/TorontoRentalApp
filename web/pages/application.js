// Purrperty public pages: a rental application.
// One link per person. Each adult fills in and sends their own part; the
// person who started it also answers for the household and adds the others.
// Only lawful questions: nothing on the Human Rights Code's protected
// grounds, never where income comes from, no SIN, no ID uploads.
"use strict";

Purrperty.register("application", (page, { act }) => {
  const { h, show, message } = Purrperty;
  const l = page.listing || {};
  const a = l.address || {};
  const where = [a.unit ? `Unit ${a.unit}` : null, a.line1, a.city].filter(Boolean).join(", ");
  const money = (n) => Number(n).toLocaleString("en-CA", { style: "currency", currency: "CAD", maximumFractionDigits: 0 });
  const me = page.me || {};
  const house = page.household; // only for the primary applicant
  const isPrimary = page.role === "primary";
  const landlord = l.landlord || "The landlord";

  const header = h("div", { class: "panel ink" },
    h("div", { class: "banner" }, "Rental application"),
    h("h1", null, l.title || "Application"),
    where ? h("p", { class: "muted" }, where) : null,
    l.rent ? h("p", { class: "price" }, money(l.rent), h("span", { class: "muted" }, " / month")) : null);

  const people = () => h("div", { class: "panel" },
    h("div", { class: "banner" }, "On this application"),
    ...(page.people || []).map((p) => h("p", { class: "signer-row" },
      h("span", null, `${p.name}${p.is_me ? " (you)" : ""} · ${roleName(p.role)}`),
      h("span", { class: p.done ? "chip gold" : "chip" }, p.done ? "Sent" : "Not sent yet"))));

  // ── Screening the landlord asked for ────────────────────────────────────
  // Consent (and payment, when the applicant pays) happens on the screening
  // company's own page. Results never come here: the company gives the
  // applicant their own copy.
  const agency = (id) => ({ certn: "Certn" }[id] || "the screening company");
  const checkName = (c) => ({ credit: "credit report", criminal: "criminal record check", tenant_records: "tenant records check" }[c] || c);
  const screening = () => {
    const open = (page.screenings || []).filter((s) => s.status !== "complete");
    const done = (page.screenings || []).filter((s) => s.status === "complete");
    if (!open.length && !done.length) return null;
    return h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Screening"),
      ...open.map((s) => h("div", null,
        h("p", null, `${landlord} asked for a ${s.checks.map(checkName).join(" and ")} through ${agency(s.provider)}.`),
        h("p", { class: "muted small" }, s.payer === "applicant"
          ? `${agency(s.provider)} asks for your consent and the fee on their own page. Nothing is checked until you agree.`
          : `${landlord} pays for it. ${agency(s.provider)} asks for your consent on their own page; nothing is checked until you agree.`),
        s.invite_url ? h("a", { class: "button", href: s.invite_url, rel: "noopener noreferrer", target: "_blank" },
          s.status === "action_needed" ? `Finish with ${agency(s.provider)}` : `Go to ${agency(s.provider)}`)
          : h("p", { class: "muted small" }, `${agency(s.provider)} will email you.`))),
      ...done.map((s) => h("p", { class: "muted small" },
        `Your ${s.checks.map(checkName).join(" and ")} is done. ${agency(s.provider)} can give you your own copy.`)));
  };

  // ── Outcomes ─────────────────────────────────────────────────────────────
  const outcome = {
    approved: ["Approved", `Good news: ${landlord} approved your application. They'll be in touch about the lease.`],
    withdrawn: ["Withdrawn", "This application was withdrawn."],
    submitted: ["Sent", `Everyone's part is in. ${landlord} is reviewing your application and will let you know.`],
  }[page.status];
  if (page.status === "declined") {
    return show(header, h("div", { class: "panel" }, h("h2", null, "Not this time"),
      h("p", null, declineText(page.decline_reason)),
      page.decline_reason === "screening_result" ? h("p", null,
        `This decision was based in part on a report from ${agency(page.screening_agency)}. You can ask them for a copy of your report and to correct anything wrong in it (Ontario Consumer Reporting Act).`) : null,
      h("p", { class: "muted small" }, "In Ontario, everyone has the right to equal treatment in housing under the Human Rights Code.")));
  }
  if (outcome) return show(header, h("div", { class: "panel" }, h("h2", null, outcome[0]), h("p", null, outcome[1])), screening(), people());
  if (me.submitted_at) {
    return show(header, h("div", { class: "panel" }, h("h2", null, "Your part is sent"),
      h("p", null, "Thanks! The application goes to the landlord once everyone on it has sent their part.")), screening(), people());
  }

  // ── The form ─────────────────────────────────────────────────────────────
  const field = (label, input, hint) => Purrperty.field(label, input, hint);
  const text = (value, attrs) => h("input", { type: "text", maxlength: 200, value: value ?? "", ...attrs });
  const yesNo = (value, first) => {
    const s = h("select", null, h("option", { value: "" }, "Choose"),
      ...(first === "no" ? [["false", "No"], ["true", "Yes"]] : [["true", "Yes"], ["false", "No"]])
        .map(([v, t]) => h("option", { value: v }, t)));
    s.value = value == null ? "" : String(value);
    return s;
  };

  // Up to three rows of the same small fields, e.g. past homes.
  function rows(title, addLabel, keys, labels, items, hint) {
    const list = h("div");
    const add = h("button", { type: "button", class: "secondary" }, addLabel);
    const inputs = [];
    const addRow = (item = {}) => {
      if (inputs.length >= 3) return;
      const row = Object.fromEntries(keys.map((k) => [k, text(item[k])]));
      inputs.push(row);
      list.append(h("div", { class: "panel" }, ...keys.map((k) => field(labels[k], row[k]))));
      add.disabled = inputs.length >= 3;
    };
    (items || []).forEach(addRow);
    if (!inputs.length) addRow();
    add.addEventListener("click", () => addRow());
    return {
      node: h("div", null, h("h2", null, title), hint ? h("p", { class: "muted small" }, hint) : null, list, add),
      value: () => inputs.map((r) => Object.fromEntries(keys.map((k) => [k, r[k].value.trim()]))).filter((r) => Object.values(r).some(Boolean)),
    };
  }

  const name = text(me.name, { autocomplete: "name", maxlength: 120 });
  const email = h("input", { type: "email", autocomplete: "email", maxlength: 200, value: me.email ?? "" });
  const phone = h("input", { type: "tel", autocomplete: "tel", maxlength: 20, value: me.phone ?? "" });

  const work = rows("Work", "Add another job", ["employer", "title", "since", "contact"],
    { employer: "Employer or school", title: "Role", since: "Since (month and year)", contact: "Who can confirm it (name, phone or email)" },
    me.employment);
  const income = h("input", { type: "number", min: 0, step: 50, inputmode: "decimal", value: me.monthly_income ?? "" });
  const incomeNote = text(me.income_note, { maxlength: 300, placeholder: "Optional" });
  const homes = rows("Past homes", "Add another home", ["address", "from", "to", "rent", "landlord", "landlord_contact"],
    { address: "Address", from: "From", to: "To", rent: "Monthly rent", landlord: "Landlord's name", landlord_contact: "Landlord's phone or email" },
    me.rental_history, "The last three years, newest first. Leave it blank if this is your first rental.");
  const refs = rows("References", "Add another reference", ["name", "relationship", "contact"],
    { name: "Name", relationship: "How they know you", contact: "Phone or email" },
    me.references, isPrimary && page.wants_references ? `${landlord} asks for ${page.wants_references}. Not family members, please.` : null);

  // Household (primary only).
  let household = null;
  const hh = {};
  if (isPrimary && house) {
    hh.moveIn = h("input", { type: "date", value: house.move_in_on ?? "" });
    hh.occupants = h("input", { type: "number", min: 1, max: 20, inputmode: "numeric", value: house.occupants ?? "" });
    hh.pets = yesNo(house.has_pets);
    hh.petsDetail = text(house.pets_detail, { placeholder: "e.g. one cat" });
    hh.smokes = yesNo(house.smokes, "no");
    const answered = Object.fromEntries((house.answers || []).map((x) => [x.question, x.answer]));
    hh.answers = (house.questions || []).map((q) => ({ id: q.id, input: h("textarea", { rows: 2, maxlength: 1000 }, answered[q.text] ?? ""), text: q.text }));
    household = h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Your household"),
      field("When would you like to move in?", hh.moveIn),
      field("How many people will live here?", hh.occupants, "Everyone, including children."),
      field("Any pets?", hh.pets), field("If so, what?", hh.petsDetail),
      field("Does anyone smoke?", hh.smokes),
      ...hh.answers.map((q) => field(q.text, q.input)));
  }

  // Adding the other adults (primary only).
  let adders = null;
  if (isPrimary) {
    const pName = text("", { maxlength: 120, autocomplete: "off" });
    const pEmail = h("input", { type: "email", maxlength: 200, autocomplete: "off" });
    const pRole = h("select", null, h("option", { value: "co_applicant" }, "Will live here"), h("option", { value: "guarantor" }, "Guarantor (won't live here)"));
    const pError = h("p", { class: "error", role: "alert" });
    const pOut = h("div");
    const pAdd = h("button", { type: "button", class: "secondary" }, "Add this person");
    pAdd.addEventListener("click", async () => {
      pError.textContent = "";
      pAdd.disabled = true;
      try {
        const { result } = await act("add_person", { name: pName.value.trim(), email: pEmail.value.trim(), role: pRole.value });
        const link = `${location.origin}${location.pathname}#${result.token}`;
        pOut.append(h("div", { class: "panel" },
          h("p", null, `Send this link to ${result.name}. It opens their own part of the application:`),
          h("p", { class: "small" }, h("a", { href: link, rel: "noopener" }, link)),
          h("p", { class: "muted small" }, "Keep it private: whoever has the link can fill in their part.")));
        pName.value = ""; pEmail.value = "";
      } catch (e) {
        pError.textContent = e.message || "That didn't work. Try again.";
      }
      pAdd.disabled = false;
    });
    adders = h("div", { class: "panel" },
      h("div", { class: "banner" }, "Other adults"),
      h("p", { class: "muted small" }, "Everyone 18 or older who'll live here fills in their own part, and so does a guarantor if you have one."),
      field("Name", pName), field("Email", pEmail), field("They…", pRole), pError, pAdd, pOut);
  }

  // Files.
  const docs = h("div");
  const listDoc = (d) => {
    const remove = h("button", { type: "button", class: "secondary" }, "Remove");
    const row = h("p", { class: "signer-row" }, h("span", null, `${d.file_name} · ${docKind(d.kind)}`), remove);
    remove.addEventListener("click", async () => {
      remove.disabled = true;
      try { await act("remove_document", { document_id: d.id }); row.remove(); } catch { remove.disabled = false; }
    });
    docs.append(row);
  };
  (me.documents || []).forEach(listDoc);
  const fileKind = h("select", null,
    h("option", { value: "proof_of_income" }, "Pay stub or proof of income"),
    h("option", { value: "employment_letter" }, "Letter from work or school"),
    h("option", { value: "reference_letter" }, "Reference letter"),
    h("option", { value: "other" }, "Something else"));
  const file = h("input", { type: "file", accept: "application/pdf,image/jpeg,image/png,image/heic" });
  const fileError = h("p", { class: "error", role: "alert" });
  file.addEventListener("change", async () => {
    const f = file.files && file.files[0];
    if (!f) return;
    fileError.textContent = "";
    file.disabled = true;
    try {
      const { result } = await act("upload", { kind: fileKind.value, file_name: f.name, content_type: f.type, size: f.size });
      if (!result || !result.upload_url) throw { message: "Uploads aren't working right now. Try again later." };
      const body = new FormData();
      body.append("cacheControl", "3600");
      body.append("", f);
      const put = await fetch(result.upload_url, { method: "PUT", body, credentials: "omit", referrerPolicy: "no-referrer" });
      if (!put.ok) throw { message: "The file didn't upload. Try again." };
      const done = await act("confirm_upload", { document_id: result.document_id });
      listDoc(done.result);
    } catch (e) {
      fileError.textContent = e.message || "The file didn't upload. Try again.";
    }
    file.value = "";
    file.disabled = false;
  });

  // Saving and sending.
  const values = () => {
    const data = {
      name: name.value.trim(), email: email.value.trim(), phone: phone.value.trim(),
      employment: work.value(), monthly_income: income.value, income_note: incomeNote.value.trim(),
      rental_history: homes.value(), references: refs.value(),
    };
    if (isPrimary && house) {
      Object.assign(data, {
        move_in_on: hh.moveIn.value, occupants: hh.occupants.value, has_pets: hh.pets.value,
        pets_detail: hh.petsDetail.value.trim(), smokes: hh.smokes.value,
        answers: Object.fromEntries(hh.answers.map((q) => [q.id, q.input.value.trim()])),
      });
    }
    return data;
  };
  const status = h("p", { class: "muted small", role: "status" });
  const error = h("p", { class: "error", role: "alert" });
  const save = h("button", { type: "button", class: "secondary" }, "Save and finish later");
  const consent = h("input", { type: "checkbox" });
  const send = h("button", { type: "button" }, "Send my part");
  save.addEventListener("click", async () => {
    error.textContent = ""; status.textContent = "";
    save.disabled = true;
    try { await act("save", values()); status.textContent = "Saved. Come back to this link any time."; }
    catch (e) { error.textContent = e.message || "That didn't save. Try again."; }
    save.disabled = false;
  });
  send.addEventListener("click", async () => {
    error.textContent = ""; status.textContent = "";
    send.disabled = true;
    try {
      await act("save", values());
      const { result } = await act("submit", { consent: consent.checked });
      message(result.complete ? "Application sent!" : "Your part is sent",
        result.complete ? `${landlord} has your application and will let you know.`
          : "The application goes to the landlord once everyone on it has sent their part.");
    } catch (e) {
      error.textContent = e.message || "That didn't send. Try again.";
      send.disabled = false;
    }
  });
  let withdraw = null;
  if (isPrimary) {
    withdraw = h("button", { type: "button", class: "secondary" }, "Withdraw the application");
    withdraw.addEventListener("click", async () => {
      if (!confirm("Withdraw this application? It can't be undone.")) return;
      try { await act("withdraw", {}); message("Withdrawn", "Your application was withdrawn."); }
      catch (e) { error.textContent = e.message || "That didn't go through."; }
    });
  }

  show(
    header,
    h("p", { class: "muted small" }, `Hi ${me.name || "there"}. This link is just for you: it opens your part of the application, so don't share it.`),
    household,
    h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "About you"),
      field("Your name", name), field("Email", email), field("Phone", phone)),
    adders,
    h("div", { class: "panel ink" },
      work.node,
      field("Total monthly income, before tax", income, "Include all of it. You don't have to say where it comes from."),
      field("Anything to add about income", incomeNote)),
    h("div", { class: "panel ink" }, homes.node),
    h("div", { class: "panel ink" }, refs.node),
    h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Documents"),
      h("p", { class: "muted small" }, "PDFs or photos, up to 10 MB each. Don't upload ID, your SIN or bank account numbers; the landlord can ask to see ID in person."),
      docs, field("What is it?", fileKind), field("File", file), fileError),
    (page.people || []).length > 1 ? people() : null,
    h("div", { class: "panel ink" },
      h("div", { class: "banner" }, "Send"),
      h("label", { class: "check" }, consent,
        `I agree to share this application with ${landlord} so they can decide on it, and to them checking what I've written with the people I've listed. It's true to the best of my knowledge.`),
      status, error, send, save, withdraw),
    h("p", { class: "muted small" }, "In Ontario, everyone has the right to equal treatment in housing under the Human Rights Code."),
  );
});

function roleName(role) {
  return { primary: "Applicant", co_applicant: "Co-applicant", guarantor: "Guarantor" }[role] || "Applicant";
}

function docKind(kind) {
  return { proof_of_income: "Proof of income", employment_letter: "Letter from work or school", reference_letter: "Reference letter" }[kind] || "Document";
}

function declineText(reason) {
  return {
    chose_another_applicant: "The landlord chose another applicant for this home. Thank you for applying.",
    unit_no_longer_available: "This home is no longer available. Thank you for applying.",
    move_in_date: "The move-in dates didn't line up with when the home is free.",
    occupancy_limit: "The household is larger than the unit's occupancy limit under fire and building codes.",
    smoking: "This home is no-smoking.",
    incomplete: "Some required parts of the application were missing.",
    could_not_verify: "The landlord couldn't confirm some of the information on the application.",
    references: "The landlord couldn't get the references they needed.",
    rental_history: "The landlord decided not to go ahead after checking rental history.",
    screening_result: "The landlord decided not to go ahead after a screening report you agreed to.",
  }[reason] || "The landlord decided not to go ahead with this application.";
}
