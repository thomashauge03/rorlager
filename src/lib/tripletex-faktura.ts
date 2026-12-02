// Vegen tilbake frå Tripletex: kva som har skjedd med ordren etter at han blei
// laga – fakturert, forfall, betalt, purra, kreditert eller sletta. Lesen av
// kantfunksjonen tripletex-faktura, som berre les. Ingenting her blir lagra.

import { supabase } from "@/integrations/supabase/client";
import { kr, shortDate } from "@/lib/format";

export type Purring = { type: string; dato: string | null };

export type Fakturastatus = {
  ordreId: number;
  fakturanr: number | null;
  dato: string | null;
  forfall: string | null;
  belop: number | null;
  utestaaende: number | null;
  kreditert: boolean;
  heltKreditert: boolean;
  purring: Purring | null;
};

/** Fakturaene per ordre-id, og ordrane som ikkje finst lenger (null = kunne ikkje sjekkast) */
export type Ordrestatus = { fakturaer: Map<number, Fakturastatus>; slettet: Set<number> | null };

export const QK_TRIPLETEX_FAKTURA = ["tripletex", "faktura"];

const heiltal = (x: unknown): x is number => typeof x === "number" && Number.isSafeInteger(x) && x > 0;
const tal = (x: unknown): number | null => (typeof x === "number" && Number.isFinite(x) ? x : null);
const dato = (x: unknown): string | null => (typeof x === "string" && /^\d{4}-\d{2}-\d{2}$/.test(x) ? x : null);

/** Svaret frå funksjonen, lese varsamt. null: Tripletex er ikkje sett opp */
export function lesSvar(d: unknown): Ordrestatus | null {
  const s = d as { fakturaer?: unknown; slettet?: unknown; grunn?: unknown } | null;
  if (s && s.fakturaer === null && s.grunn === "ikke satt opp") return null;
  if (!s || !Array.isArray(s.fakturaer)) throw new Error("Tripletex svarte med noe vi ikke forventet.");
  const fakturaer = new Map<number, Fakturastatus>();
  for (const x of s.fakturaer as Record<string, unknown>[]) {
    if (!x || !heiltal(x.ordreId)) continue;
    const p = x.purring as Record<string, unknown> | null;
    fakturaer.set(x.ordreId, {
      ordreId: x.ordreId,
      fakturanr: heiltal(x.fakturanr) ? x.fakturanr : null,
      dato: dato(x.dato),
      forfall: dato(x.forfall),
      belop: tal(x.belop),
      utestaaende: tal(x.utestaaende),
      kreditert: x.kreditert === true,
      heltKreditert: x.kreditert === true && x.heltKreditert === true,
      purring: p && typeof p.type === "string" ? { type: p.type, dato: dato(p.dato) } : null,
    });
  }
  const slettet = Array.isArray(s.slettet) ? new Set((s.slettet as unknown[]).filter(heiltal)) : null;
  return { fakturaer, slettet };
}

/** Les status for alle ordrane våre. Kastar med ei melding kontoret kan lese */
export async function hentFakturastatus(): Promise<Ordrestatus | null> {
  const { data, error } = await supabase.functions.invoke("tripletex-faktura", { body: {} });
  if (error) {
    let detalj = "";
    const ctx = (error as { context?: Response }).context;
    if (ctx && typeof ctx.json === "function") {
      try {
        const kropp = await ctx.json();
        detalj = typeof kropp?.feil === "string" ? kropp.feil : "";
      } catch {
        /* den generiske teksten får stå */
      }
    }
    throw new Error(detalj || "Fikk ikke lest fakturastatusen fra Tripletex.");
  }
  return lesSvar(data);
}

/* ------------------------------------------------------------------ */
/* Tolking                                                              */
/* ------------------------------------------------------------------ */

/** I dag i Noreg, YYYY-MM-DD */
export const idagNorsk = (naa = new Date()) =>
  new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Oslo", year: "numeric", month: "2-digit", day: "2-digit" }).format(naa);

const PURRENAMN: Record<string, string> = {
  SOFT_REMINDER: "Betalingspåminnelse sendt",
  REMINDER: "Purret",
  NOTICE_OF_DEBT_COLLECTION: "Inkassovarsel sendt",
  DEBT_COLLECTION: "Sendt til inkasso",
};

export type FakturaVisning = {
  tekst: string;
  tone: "ok" | "vent" | "advar" | "feil";
  /** Ei line til under, eller null */
  detalj: string | null;
};

/** Fakturaen er betalt (ingenting utestående) */
export const erBetalt = (f: Fakturastatus) => !f.kreditert && f.utestaaende !== null && f.utestaaende <= 0;

/** Forfallen og ikkje betalt */
export const erForfalt = (f: Fakturastatus, idag: string) =>
  !f.kreditert && (f.utestaaende ?? 0) > 0 && !!f.forfall && f.forfall < idag;

/**
 * Linja under grunnlaget. null når grunnlaget ikkje har ein ordre med id, eller
 * statusen ikkje er lesen: då blir ingenting vist, heller enn noko som kan vere feil.
 */
export function fakturaVisning(ordreId: number | null | undefined, status: Ordrestatus | null | undefined, idag: string): FakturaVisning | null {
  if (!ordreId || !status) return null;
  const f = status.fakturaer.get(ordreId);

  if (!f) {
    if (status.slettet?.has(ordreId)) {
      return {
        tekst: "Ordren finnes ikke lenger i Tripletex",
        tone: "feil",
        detalj: "Noen har slettet den der. Skal bestillingene faktureres på nytt, angre grunnlaget her og lag et nytt.",
      };
    }
    return { tekst: "Ikke fakturert ennå", tone: "vent", detalj: null };
  }

  const nr = f.fakturanr ? `Faktura ${f.fakturanr}` : "Faktura";
  const laga = f.dato ? ` · ${shortDate(f.dato)}` : "";

  if (f.kreditert) {
    return {
      tekst: `${nr} er kreditert`,
      tone: "advar",
      detalj: f.heltKreditert
        ? "Hele fakturaen er kreditert. Skal bestillingene faktureres på nytt, angre grunnlaget her og lag et nytt."
        : "Ser ikke ut til å være kreditert fullt. Se på fakturaen i Tripletex.",
    };
  }

  if (erBetalt(f)) return { tekst: `Betalt · ${nr.toLowerCase()}${laga}`, tone: "ok", detalj: null };

  const ute = f.utestaaende ?? 0;
  const delbetalt = f.belop !== null && ute > 0 && ute < f.belop - 0.005;
  const belop = `${delbetalt ? "Delbetalt, u" : "U"}testående ${kr(ute)} kr`;
  const purring = f.purring ? `${PURRENAMN[f.purring.type] ?? "Purret"}${f.purring.dato ? ` ${shortDate(f.purring.dato)}` : ""}.` : null;

  if (erForfalt(f, idag)) {
    return {
      tekst: `Forfalt ${shortDate(f.forfall)} · ${nr.toLowerCase()}`,
      tone: "advar",
      detalj: [belop + ".", purring].filter(Boolean).join(" "),
    };
  }
  return {
    tekst: `Fakturert · ${nr.toLowerCase()}${laga}`,
    tone: "ok",
    detalj: [`${belop}${f.forfall ? `, forfaller ${shortDate(f.forfall)}` : ""}.`, purring].filter(Boolean).join(" "),
  };
}

/* ------------------------------------------------------------------ */
/* Kven skuldar                                                         */
/* ------------------------------------------------------------------ */

export type Skuldar = {
  kunde: string;
  /** Grunnlaga med noko utestående */
  grunnlag: number[];
  utestaaende: number;
  forfalt: number;
  /** Det eldste forfallet som ikkje er betalt, YYYY-MM-DD */
  eldsteForfall: string | null;
  purra: boolean;
};

/**
 * Kundane som skuldar noko på fakturaer frå grunnlaga våre, med mest forfalt
 * først. Berre fakturaer som er lesne frå Tripletex: ein ordre utan faktura
 * skuldar ingen noko enno.
 */
export function skuldarar(
  grunnlag: { id: string; invoice_number: number; customer_name: string }[],
  ordreFor: (invoiceId: string) => number | null | undefined,
  status: Ordrestatus,
  idag: string,
): Skuldar[] {
  const per = new Map<string, Skuldar>();
  for (const g of grunnlag) {
    const id = ordreFor(g.id);
    const f = id ? status.fakturaer.get(id) : undefined;
    if (!f || f.kreditert || !(f.utestaaende && f.utestaaende > 0)) continue;
    const kunde = g.customer_name || "Uten navn";
    const s = per.get(kunde) ?? { kunde, grunnlag: [], utestaaende: 0, forfalt: 0, eldsteForfall: null, purra: false };
    s.grunnlag.push(g.invoice_number);
    s.utestaaende += f.utestaaende;
    if (erForfalt(f, idag)) s.forfalt += f.utestaaende;
    if (f.forfall && (!s.eldsteForfall || f.forfall < s.eldsteForfall)) s.eldsteForfall = f.forfall;
    if (f.purring) s.purra = true;
    per.set(kunde, s);
  }
  return [...per.values()].sort((a, b) => b.forfalt - a.forfalt || b.utestaaende - a.utestaaende || a.kunde.localeCompare(b.kunde, "nb"));
}
