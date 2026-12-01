// Where the public-pages API lives. Set once when Supabase is added:
//   https://<project-ref>.supabase.co/functions/v1/public-pages
// The anon key is public by design (RLS and the SQL functions decide
// everything); Supabase's gateway asks for it on every call.
window.PURRPERTY = {
  api: "",
  anonKey: "",
};
