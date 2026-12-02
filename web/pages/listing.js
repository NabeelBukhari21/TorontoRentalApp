// Purrperty public pages: a rental listing.
"use strict";

Purrperty.register("listing", (page) => {
  const { h, show } = Purrperty;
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
    h("p", { class: "muted small" }, `Listed by ${page.landlord}. In Ontario, everyone has the right to equal treatment in housing under the Human Rights Code.`),
  );
});
