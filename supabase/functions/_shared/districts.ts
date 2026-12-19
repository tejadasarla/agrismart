// Telangana district names as DES (Directorate of Economics & Statistics) spells them,
// and the other spellings farmers type, so "Ranga Reddy" or "Jogulamba Gadwal" find their yields.

const DES_DISTRICTS = [
  "Adilabad", "Bhadradri", "Hanumakonda", "Hyderabad", "Jagitial", "Jangoan", "Jayashankar", "Jogulamba",
  "Kamareddy", "Karimnagar", "Khammam", "Komaram bheem asifabad", "Mahabubabad", "Mahbubnagar",
  "Mancherial", "Medak", "Medchal", "Mulugu", "Nagarkurnool", "Nalgonda", "Narayanapet", "Nirmal",
  "Nizamabad", "Peddapalli", "Rajanna", "Rangareddi", "Sangareddy", "Siddipet", "Suryapet",
  "Vikarabad", "Wanaparthy", "Warangal", "Yadadri",
];

const ALIASES: Record<string, string> = {
  "ranga reddy": "Rangareddi", "rangareddy": "Rangareddi", "rr": "Rangareddi",
  "jogulamba gadwal": "Jogulamba", "gadwal": "Jogulamba",
  "bhadradri kothagudem": "Bhadradri", "kothagudem": "Bhadradri",
  "jayashankar bhupalpally": "Jayashankar", "jayashankar bhupalapally": "Jayashankar", "bhupalpally": "Jayashankar",
  "rajanna sircilla": "Rajanna", "sircilla": "Rajanna",
  "yadadri bhuvanagiri": "Yadadri", "bhuvanagiri": "Yadadri", "bhongir": "Yadadri",
  "hanamkonda": "Hanumakonda", "hanmakonda": "Hanumakonda", "warangal urban": "Hanumakonda",
  "warangal rural": "Warangal",
  "jangaon": "Jangoan", "janagaon": "Jangoan", "jangoan": "Jangoan",
  "mahabubnagar": "Mahbubnagar", "mahaboobnagar": "Mahbubnagar", "mahbubnagar": "Mahbubnagar", "palamuru": "Mahbubnagar",
  "narayanpet": "Narayanapet",
  "medchal malkajgiri": "Medchal", "malkajgiri": "Medchal",
  "kumuram bheem": "Komaram bheem asifabad", "kumuram bheem asifabad": "Komaram bheem asifabad",
  "komaram bheem": "Komaram bheem asifabad", "asifabad": "Komaram bheem asifabad",
  "jagtial": "Jagitial", "jagityal": "Jagitial",
  "peddapalle": "Peddapalli", "peddapally": "Peddapalli",
  "mancheriyal": "Mancherial", "nagar kurnool": "Nagarkurnool", "wanaparthi": "Wanaparthy",
  "sangareddi": "Sangareddy", "kamareddi": "Kamareddy", "nalgonda": "Nalgonda",
};

const clean = (s: string) =>
  s.toLowerCase().replace(/\bdist(rict)?\b\.?/g, " ").replace(/[^a-z]+/g, " ").trim().replace(/\s+/g, " ");

/** The DES spelling of a district the farmer typed, or null if it isn't a Telangana district. */
export function desDistrict(name: string | null | undefined): string | null {
  if (!name) return null;
  const c = clean(name);
  if (!c) return null;
  if (ALIASES[c]) return ALIASES[c];
  const exact = DES_DISTRICTS.find((d) => clean(d) === c);
  if (exact) return exact;
  // "Nizamabad urban", "Khammam town": the first word is usually enough.
  const first = c.split(" ")[0];
  return ALIASES[first] ?? DES_DISTRICTS.find((d) => clean(d).split(" ")[0] === first) ?? null;
}
