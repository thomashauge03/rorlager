/**
 * Kva som har skjedd med ordrane våre i Tripletex etter at dei blei laga:
 * fakturert, forfall, betalt eller utestående, purra, kreditert eller sletta.
 *
 * Teken frå grus-appen (hauge-maskin-grus/supabase/functions/tripletex-faktura),
 * med forfall og purringar i tillegg.
 *
 * BERRE LESING. Fila kallar tre adresser: tokenbytet (sesjonstoken i
 * ../tripletex-ordre/api.ts), GET /invoice og GET /order. Ein faktura i Tripletex
 * har ei liste over ordrane han blei laga av, og det er ho som blir lesen.
 * Ingenting blir oppretta, endra eller sletta, og ingenting blir skrive i basen.
 *
 * «Sendt til kunden» finst ikkje i API-et (InvoiceSend-skjemaet har ikkje noko
 * endepunkt, og ehfSendStatus gjeld berre gamle EHF-ar). Når ein faktura blir
 * laga i Tripletex, blir han send same stad. Difor er «fakturert» det appen viser.
 *
 * Berre ordrar som står i pipe_tripletex_ko, blir det svara på: ei id utanfor
 * køen er ikkje vår ordre. Køen blir lesen med kallaren sitt token, så RLS
 * (hm_er_kontor) avgjer.
 *
 * FØRESPURNAD (POST, med kallaren si innlogging, berre kontoret): {}
 *
 * SVAR, 200 om ikkje anna er sagt:
 *   { fakturaer: [Fakturastatus, ...], slettet: [ordreId, ...] | null }
 *       fakturaer: éin per ordre som er fakturert. Ein ordre utan faktura er ikkje med.
 *       slettet: ordrar som ikkje finst lenger i Tripletex. null når det ikkje kunne sjekkast.
 *   { fakturaer: null, grunn: "ikke satt opp" }   hemmelegheita manglar
 *   { feil }  med 401/403/405/500/502
 *
 * Feilteksten er vår eigen. Svaret frå Tripletex blir ikkje sitert (utviklarvilkåra, punkt 2.2.4).
 */

import { sesjonstoken, TripletexFeil } from "../tripletex-ordre/api.ts";

export type Purring = {
  /** SOFT_REMINDER | REMINDER | NOTICE_OF_DEBT_COLLECTION | DEBT_COLLECTION */
  type: string;
  /** YYYY-MM-DD */
  dato: string | null;
};

export type Fakturastatus = {
  ordreId: number;
  fakturanr: number | null;
  /** YYYY-MM-DD */
  dato: string | null;
  /** YYYY-MM-DD */
  forfall: string | null;
  /** Beløpet på fakturaen, inkl. mva */
  belop: number | null;
  /** Det som ikkje er betalt enno. 0 = betalt */
  utestaaende: number | null;
  kreditert: boolean;
  /** Kreditnotaene på ordren dekkjer heile det som er fakturert på han */
  heltKreditert: boolean;
  /** Den siste purringa, eller null */
  purring: Purring | null;
};

const BASE = "https://tripletex.no/v2";
const SIDE = 1000;
const MAKS_SIDER = 20;
const TIDSGRENSE_MS = 20_000;

/** Fakturaene blir lesne frå denne dagen. Integrasjonen kom 28.10.2026 */
export const FORSTE_DAG = "2026-10-01";

const PURRETYPAR = new Set(["SOFT_REMINDER", "REMINDER", "NOTICE_OF_DEBT_COLLECTION", "DEBT_COLLECTION"]);

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const svar = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { ...CORS, "Content-Type": "application/json" } });

type Json = Record<string, unknown>;
const erObjekt = (x: unknown): x is Json => !!x && typeof x === "object" && !Array.isArray(x);
const heiltalOver0 = (x: unknown): x is number => typeof x === "number" && Number.isSafeInteger(x) && x > 0;
const tal = (x: unknown): number | null => (typeof x === "number" && Number.isFinite(x) ? x : null);
const isoDato = (x: unknown): string | null => (typeof x === "string" && /^\d{4}-\d{2}-\d{2}$/.test(x) ? x : null);

/** I morgon i Noreg, som YYYY-MM-DD. invoiceDateTo i Tripletex er til, ikkje til og med */
export function iMorgon(naa: Date): string {
  const d = new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Oslo", year: "numeric", month: "2-digit", day: "2-digit" }).format(naa);
  const t = new Date(`${d}T12:00:00Z`);
  t.setUTCDate(t.getUTCDate() + 1);
  return t.toISOString().slice(0, 10);
}

/**
 * Ordrane som framleis finst. Datoane må vere med (dei er påkravde), og er så vide
 * at alle ordrar er innanfor: ordredatoen kan vere lenge før integrasjonen.
 */
export const ordreAdresse = (ider: number[], til: string) =>
  `${BASE}/order?id=${ider.join(",")}&orderDateFrom=2000-01-01&orderDateTo=${til}&fields=id&count=${SIDE}`;

export const fakturaAdresse = (fra: number, til: string) =>
  `${BASE}/invoice?invoiceDateFrom=${FORSTE_DAG}&invoiceDateTo=${til}` +
  `&fields=id,invoiceNumber,invoiceDate,invoiceDueDate,amount,amountOutstanding,isCredited,isCreditNote,orders(id),reminders(type,reminderDate)` +
  `&from=${fra}&count=${SIDE}`;

async function hentSide(hent: typeof fetch, token: string, url: string): Promise<{ status: number; json: unknown }> {
  const styring = new AbortController();
  const tid = setTimeout(() => styring.abort(), TIDSGRENSE_MS);
  try {
    const r = await hent(url, {
      method: "GET",
      headers: { Authorization: `Basic ${btoa(`0:${token}`)}`, Accept: "application/json" },
      signal: styring.signal,
    });
    if (r.status < 200 || r.status >= 300) return { status: r.status, json: null };
    try {
      return { status: r.status, json: JSON.parse(await r.text()) };
    } catch {
      return { status: r.status, json: null };
    }
  } catch {
    return { status: 0, json: null };
  } finally {
    clearTimeout(tid);
  }
}

function sidefeil(status: number): string {
  if (status === 0) return "Fikk ikke svar fra Tripletex. Prøv igjen.";
  if (status === 403) return "API-nøkkelen har ikke tilgang til å lese fakturaer i Tripletex.";
  if (status === 429) return "For mange kall mot Tripletex. Vent litt og prøv igjen.";
  return `Tripletex ga ikke fakturaene (HTTP ${status}). Prøv igjen.`;
}

/** Den siste purringa på fakturaen, eller null */
export function sistePurring(x: unknown): Purring | null {
  if (!Array.isArray(x)) return null;
  let best: Purring | null = null;
  for (const p of x) {
    if (!erObjekt(p) || typeof p.type !== "string" || !PURRETYPAR.has(p.type)) continue;
    const ny = { type: p.type, dato: isoDato(p.reminderDate) };
    if (!best || (ny.dato ?? "") >= (best.dato ?? "")) best = ny;
  }
  return best;
}

/** Fakturastatus for ordrane vi spør om. Kastar aldri */
export async function hentFakturaer(
  hent: typeof fetch,
  token: string,
  ordreIder: ReadonlySet<number>,
  naa: Date,
): Promise<{ fakturaer: Fakturastatus[] } | { feil: string }> {
  const funnen = new Map<number, Fakturastatus>();
  // Per ordre, i øre: alt som er fakturert, og alt som er kreditert. Avgjer om krediteringa er heil
  const fakturert = new Map<number, number>();
  const kreditnota = new Map<number, number>();
  const ore = (kr: number) => Math.round(Math.abs(kr) * 100);
  const til = iMorgon(naa);
  for (let side = 0; side < MAKS_SIDER; side++) {
    const r = await hentSide(hent, token, fakturaAdresse(side * SIDE, til));
    if (r.status < 200 || r.status >= 300) return { feil: sidefeil(r.status) };
    const verdiar = erObjekt(r.json) ? r.json.values : undefined;
    if (!Array.isArray(verdiar)) return { feil: "Tripletex svarte med noe vi ikke forventet. Prøv igjen." };
    for (const f of verdiar) {
      if (!erObjekt(f) || !Array.isArray(f.orders)) continue;
      const belop = tal(f.amount);
      // Ei kreditnota er ikkje fakturaen for ordren. Ho gjer den opphavlege fakturaen kreditert, og blir berre talt
      if (f.isCreditNote === true) {
        for (const o of f.orders) {
          const id = erObjekt(o) ? o.id : undefined;
          if (heiltalOver0(id) && ordreIder.has(id) && belop !== null) kreditnota.set(id, (kreditnota.get(id) ?? 0) + ore(belop));
        }
        continue;
      }
      for (const o of f.orders) {
        const id = erObjekt(o) ? o.id : undefined;
        if (!heiltalOver0(id) || !ordreIder.has(id)) continue;
        if (belop !== null) fakturert.set(id, (fakturert.get(id) ?? 0) + ore(belop));
        const ny: Fakturastatus = {
          ordreId: id,
          fakturanr: heiltalOver0(f.invoiceNumber) ? f.invoiceNumber : null,
          dato: isoDato(f.invoiceDate),
          forfall: isoDato(f.invoiceDueDate),
          belop,
          utestaaende: tal(f.amountOutstanding),
          kreditert: f.isCredited === true,
          heltKreditert: false,
          purring: sistePurring(f.reminders),
        };
        // Har ordren fleire fakturaer (ein kreditert og ein ny), blir den nyaste som ikkje er kreditert vist
        const gammal = funnen.get(id);
        if (!gammal || (gammal.kreditert && !ny.kreditert) || (gammal.kreditert === ny.kreditert && (ny.dato ?? "") > (gammal.dato ?? ""))) {
          funnen.set(id, ny);
        }
      }
    }
    if (verdiar.length < SIDE) {
      for (const [id, f] of funnen) {
        const ut = fakturert.get(id) ?? 0;
        f.heltKreditert = f.kreditert && ut > 0 && (kreditnota.get(id) ?? 0) >= ut;
      }
      return { fakturaer: [...funnen.values()] };
    }
  }
  return { feil: "Tripletex har for mange fakturaer til at de ble lest." };
}

export async function handterFaktura(
  req: Request,
  env: (namn: string) => string | undefined,
  hent: typeof fetch,
  naa: () => Date = () => new Date(),
): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return svar({ feil: "Bare POST." }, 405);

  const URL_ = env("SUPABASE_URL");
  const ANON = env("SUPABASE_ANON_KEY");
  if (!URL_ || !ANON) return svar({ feil: "Funksjonen mangler oppsett." }, 500);

  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return svar({ feil: "Mangler innlogging." }, 401);
  const somKallar = { apikey: ANON, Authorization: auth, "Content-Type": "application/json" };

  let kontor: unknown;
  try {
    const r = await hent(`${URL_}/rest/v1/rpc/hm_er_kontor`, { method: "POST", headers: somKallar, body: "{}" });
    if (!r.ok) return svar({ feil: "Innloggingen er ikke gyldig. Logg inn på nytt." }, 401);
    kontor = await r.json();
  } catch {
    return svar({ feil: "Fikk ikke sjekket innloggingen." }, 502);
  }
  if (kontor !== true) return svar({ feil: "Bare kontoret kan se fakturastatusen." }, 403);

  const NOKKEL = env("TRIPLETEX_NOKKEL")?.trim();
  if (!NOKKEL) return svar({ fakturaer: null, grunn: "ikke satt opp" });

  // Våre eigne ordrar: dei som står i køen med ei id
  let vaare: Set<number>;
  try {
    const r = await hent(`${URL_}/rest/v1/pipe_tripletex_ko?select=tripletex_ordre_id&tripletex_ordre_id=not.is.null`, { headers: somKallar });
    if (!r.ok) return svar({ feil: "Kunne ikke lese ordrene i køen." }, 502);
    const rader: unknown = await r.json();
    vaare = new Set((Array.isArray(rader) ? rader : []).map((x) => (erObjekt(x) ? x.tripletex_ordre_id : null)).filter(heiltalOver0));
  } catch {
    return svar({ feil: "Kunne ikke lese ordrene i køen." }, 502);
  }
  if (vaare.size === 0) return svar({ fakturaer: [], slettet: [] });

  let token: string;
  try {
    token = await sesjonstoken(NOKKEL, hent);
  } catch (e) {
    return svar({ feil: e instanceof TripletexFeil ? e.message.replace(/ Ingenting er opprettet\.?/, "") : "Fikk ikke kontakt med Tripletex." }, 502);
  }

  const r = await hentFakturaer(hent, token, vaare, naa());
  if ("feil" in r) return svar({ feil: r.feil }, 502);

  /*
   * Ordrar som ikkje finst lenger: nokon har sletta dei i Tripletex. Berre når
   * svaret er eit ordentleg svar: ein feil seier ingenting om kva ordrar som finst.
   */
  const ider = [...vaare];
  const o = await hentSide(hent, token, ordreAdresse(ider, iMorgon(naa())));
  let slettet: number[] | null = null;
  const verdiar = erObjekt(o.json) ? o.json.values : undefined;
  if (o.status >= 200 && o.status < 300 && Array.isArray(verdiar)) {
    const finst = new Set(verdiar.map((v) => (erObjekt(v) ? v.id : null)).filter(heiltalOver0));
    // Ein fakturert ordre finst. Tripletex kan gøyme ein lukka ordre i lista, og han er ikkje sletta
    const fakturerte = new Set(r.fakturaer.map((f) => f.ordreId));
    slettet = ider.filter((id) => !finst.has(id) && !fakturerte.has(id));
  }

  return svar({ fakturaer: r.fakturaer, slettet });
}
