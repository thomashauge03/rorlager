// tripletex-faktura mot ein falsk base og eit falskt Tripletex. Ingenting her
// forlèt maskina.

import { describe, expect, it } from "vitest";
import { handterFaktura, iMorgon, sistePurring } from "../../supabase/functions/tripletex-faktura/faktura.ts";

// eslint-disable-next-line @typescript-eslint/no-explicit-any
type Json = any;

/** Berre lesing: tokenbytet og GET på /invoice og /order. Ingen ny adresse utan at nokon har bestemt det */
const TILLATT: RegExp[] = [
  /^POST https:\/\/tripletex\.no\/v2\/token\/session\/:createFromRefreshToken$/,
  /^GET https:\/\/tripletex\.no\/v2\/invoice\?invoiceDateFrom=\d{4}-\d{2}-\d{2}&invoiceDateTo=\d{4}-\d{2}-\d{2}&fields=[\w,()]+&from=\d+&count=1000$/,
  /^GET https:\/\/tripletex\.no\/v2\/order\?id=[\d,]+&orderDateFrom=2000-01-01&orderDateTo=\d{4}-\d{2}-\d{2}&fields=id&count=1000$/,
];

const DB = "https://db.test";
const MILJO: Record<string, string | undefined> = { SUPABASE_URL: DB, SUPABASE_ANON_KEY: "anon", TRIPLETEX_NOKKEL: "tlxr_HEMMELEG" };
const NAA = () => new Date("2026-12-02T10:00:00Z");
const json = (data: unknown, status = 200) => new Response(JSON.stringify(data), { status });

function verda(a: { ko?: number[]; fakturaer?: Json[]; ordre?: number[]; ordreStatus?: number; fakturaStatus?: number; kontor?: unknown } = {}) {
  const kall: { metode: string; url: string; auth: string }[] = [];
  const hent = (async (inn: RequestInfo | URL, init?: RequestInit) => {
    const url = String(inn);
    const metode = String(init?.method ?? "GET");
    kall.push({ metode, url, auth: String((init?.headers as Record<string, string> | undefined)?.Authorization ?? "") });
    if (url.includes("/rpc/hm_er_kontor")) return json(a.kontor ?? true);
    if (url.includes("/rest/v1/pipe_tripletex_ko")) return json((a.ko ?? []).map((id) => ({ tripletex_ordre_id: id })));
    if (url.includes("/token/")) return json({ value: { token: "sesjon" } }, 201);
    if (url.includes("/v2/invoice?")) return json({ values: a.fakturaer ?? [] }, a.fakturaStatus ?? 200);
    if (url.includes("/v2/order?")) return json({ values: (a.ordre ?? []).map((id) => ({ id })) }, a.ordreStatus ?? 200);
    return json({}, 404);
  }) as typeof fetch;
  return { kall, hent };
}

const be = () => new Request("https://f/tripletex-faktura", { method: "POST", headers: { Authorization: "Bearer jwt" }, body: "{}" });
const faktura = (nr: number, ordre: number[], ekstra: Json = {}) => ({
  id: nr * 10,
  invoiceNumber: nr,
  invoiceDate: "2026-11-01",
  invoiceDueDate: "2026-11-15",
  amount: 1250,
  amountOutstanding: 1250,
  isCredited: false,
  isCreditNote: false,
  orders: ordre.map((id) => ({ id })),
  reminders: [],
  ...ekstra,
});
const kjor = async (v: ReturnType<typeof verda>) => (await handterFaktura(be(), (n) => MILJO[n], v.hent, NAA)).json() as Promise<Json>;

describe("tripletex-faktura", () => {
  it("gir fakturaen for kvar av ordrane våre som er fakturert, med forfall", async () => {
    const v = verda({ ko: [101, 102], fakturaer: [faktura(5001, [101, 999])], ordre: [101, 102] });
    const data = await kjor(v);
    expect(data.fakturaer).toEqual([
      {
        ordreId: 101,
        fakturanr: 5001,
        dato: "2026-11-01",
        forfall: "2026-11-15",
        belop: 1250,
        utestaaende: 1250,
        kreditert: false,
        heltKreditert: false,
        purring: null,
      },
    ]);
    expect(data.slettet).toEqual([]);
  });

  it("tek med den siste purringa", async () => {
    const v = verda({
      ko: [101],
      ordre: [101],
      fakturaer: [
        faktura(5001, [101], {
          reminders: [
            { type: "SOFT_REMINDER", reminderDate: "2026-11-20" },
            { type: "REMINDER", reminderDate: "2026-11-30" },
            { type: "TULL", reminderDate: "2026-12-01" },
          ],
        }),
      ],
    });
    expect((await kjor(v)).fakturaer[0].purring).toEqual({ type: "REMINDER", dato: "2026-11-30" });
  });

  it("kallar krediteringa heil når kreditnotaene på ordren dekkjer heile fakturaen", async () => {
    const v = verda({
      ko: [101],
      ordre: [101],
      fakturaer: [faktura(5001, [101], { isCredited: true }), faktura(5002, [101], { isCreditNote: true, amount: -1250 })],
    });
    expect((await kjor(v)).fakturaer.map((f: Json) => [f.fakturanr, f.kreditert, f.heltKreditert])).toEqual([[5001, true, true]]);
  });

  it("kallar ikkje ei delvis kreditering heil", async () => {
    const v = verda({
      ko: [101],
      ordre: [101],
      fakturaer: [faktura(5001, [101], { isCredited: true }), faktura(5002, [101], { isCreditNote: true, amount: -400 })],
    });
    expect((await kjor(v)).fakturaer[0]).toMatchObject({ kreditert: true, heltKreditert: false });
  });

  it("føretrekkjer ein faktura som ikkje er kreditert", async () => {
    const v = verda({
      ko: [101],
      ordre: [101],
      fakturaer: [faktura(5001, [101], { isCredited: true }), faktura(5003, [101], { invoiceDate: "2026-11-02" })],
    });
    expect((await kjor(v)).fakturaer.map((f: Json) => [f.fakturanr, f.kreditert])).toEqual([[5003, false]]);
  });

  it("seier kva ordrar som er sletta i Tripletex", async () => {
    expect((await kjor(verda({ ko: [101, 102], ordre: [101] }))).slettet).toEqual([102]);
  });

  it("reknar ikkje ein fakturert ordre som sletta, sjølv om ordrelista ikkje har han", async () => {
    expect((await kjor(verda({ ko: [101], fakturaer: [faktura(5001, [101])], ordre: [] }))).slettet).toEqual([]);
  });

  it("seier ingenting om sletta ordrar når ordrelista feilar", async () => {
    expect((await kjor(verda({ ko: [101], ordre: [], ordreStatus: 500 }))).slettet).toBeNull();
  });

  it("spør ikkje Tripletex når ingen ordrar står i køen", async () => {
    const v = verda({ ko: [] });
    expect(await kjor(v)).toEqual({ fakturaer: [], slettet: [] });
    expect(v.kall.some((k) => k.url.includes("tripletex.no"))).toBe(false);
  });

  it("les køen med kallaren sitt token, så RLS avgjer", async () => {
    const v = verda({ ko: [101], ordre: [101] });
    await kjor(v);
    expect(v.kall.find((k) => k.url.includes("pipe_tripletex_ko"))?.auth).toBe("Bearer jwt");
  });

  it("kallar berre adresser på ja-lista, og berre lesing", async () => {
    const v = verda({ ko: [101, 102], ordre: [101] });
    await kjor(v);
    const tripletex = v.kall.filter((k) => k.url.startsWith("https://tripletex.no"));
    expect(tripletex.length).toBe(3);
    for (const k of tripletex) expect(TILLATT.some((r) => r.test(`${k.metode} ${k.url}`)), `${k.metode} ${k.url}`).toBe(true);
  });

  it("slepp ingen inn som ikkje er kontoret", async () => {
    const v = verda({ kontor: false, ko: [101] });
    expect((await handterFaktura(be(), (n) => MILJO[n], v.hent, NAA)).status).toBe(403);
    expect(v.kall.some((k) => k.url.includes("tripletex.no") || k.url.includes("pipe_tripletex_ko"))).toBe(false);
  });

  it("krev innlogging", async () => {
    const v = verda();
    const r = await handterFaktura(new Request("https://f", { method: "POST", body: "{}" }), (n) => MILJO[n], v.hent, NAA);
    expect(r.status).toBe(401);
  });

  it("seier frå når nøkkelen manglar", async () => {
    const v = verda({ ko: [101] });
    const r = await handterFaktura(be(), (n) => (n === "TRIPLETEX_NOKKEL" ? undefined : MILJO[n]), v.hent, NAA);
    expect(await r.json()).toEqual({ fakturaer: null, grunn: "ikke satt opp" });
  });

  it("gir vår eiga melding når fakturaene ikkje kan lesast", async () => {
    const r = await handterFaktura(be(), (n) => MILJO[n], verda({ ko: [101], fakturaStatus: 403 }).hent, NAA);
    expect(r.status).toBe(502);
    expect((await r.json()).feil).toMatch(/tilgang til å lese fakturaer/);
  });

  it("reknar i morgon etter norsk tid", () => {
    expect(iMorgon(new Date("2026-11-02T23:30:00Z"))).toBe("2026-11-04");
    expect(iMorgon(new Date("2026-11-02T10:00:00Z"))).toBe("2026-11-03");
  });

  it("tolererer purringar som ikkje er ei liste", () => {
    expect(sistePurring(undefined)).toBeNull();
    expect(sistePurring([{ type: "REMINDER" }])).toEqual({ type: "REMINDER", dato: null });
  });
});
