// Runs last, after every renderer script has registered.
Purrperty.start();
// A link to another token on this page (e.g. "My booking") only changes the
// hash, which doesn't reload; open the new page instead.
window.addEventListener("hashchange", () => { window.scrollTo(0, 0); Purrperty.start(); });
