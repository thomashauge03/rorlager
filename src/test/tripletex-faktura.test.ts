// Tolkinga av fakturastatusen frå Tripletex: linja under grunnlaget og kven som skuldar.

import { describe, expect, it } from "vitest";
import { fakturaVisning, lesSvar, skuldarar, type Fakturastatus, type Ordrestatus } from "@/lib/tripletex-faktura";

const IDAG = "2026-12-02";

const f = (ekstra: Partial<Fakturastatus> = {}): Fakturastatus => ({
  ordreId: 101,
  fakturanr: 5001,
  dato: "2026-11-20",
  forfall: "2026-12-04",
  belop: 1250,
  utestaaende: 1250,
  kreditert: false,
  heltKreditert: false,
  purring: null,
  ...ekstra,
});
const status = (...fakturaer: Fakturastatus[]): Ordrestatus => ({ fakturaer: new Map(fakturaer.map((x) => [x.ordreId, x])), slettet: new Set() });

describe("fakturaVisning", () => {
  it("viser ingenting før statusen er lesen, eller utan ordre", () => {
    expect(fakturaVisning(101, null, IDAG)).toBeNull();
    expect(fakturaVisning(null, status(f()), IDAG)).toBeNull();
  });

  it("ikkje fakturert enno", () => {
    expect(fakturaVisning(202, status(f()), IDAG)).toMatchObject({ tekst: "Ikke fakturert ennå", tone: "vent" });
  });

  it("fakturert, med utestående og forfall", () => {
    const v = fakturaVisning(101, status(f()), IDAG)!;
    expect(v.tone).toBe("ok");
    expect(v.tekst).toMatch(/^Fakturert · faktura 5001/);
    expect(v.detalj).toMatch(/Utestående 1\s250,00 kr, forfaller 04\.12\.26\./);
  });

  it("betalt", () => {
    expect(fakturaVisning(101, status(f({ utestaaende: 0 })), IDAG)).toMatchObject({ tone: "ok", tekst: expect.stringMatching(/^Betalt · faktura 5001/) });
  });

  it("forfalt og purra", () => {
    const v = fakturaVisning(101, status(f({ forfall: "2026-11-30", utestaaende: 500, purring: { type: "REMINDER", dato: "2026-12-01" } })), IDAG)!;
    expect(v.tone).toBe("advar");
    expect(v.tekst).toMatch(/^Forfalt 30\.11\.26/);
    expect(v.detalj).toMatch(/Delbetalt, utestående 500,00 kr\. Purret 01\.12\.26\./);
  });

  it("forfall i dag er ikkje forfalt", () => {
    expect(fakturaVisning(101, status(f({ forfall: IDAG })), IDAG)?.tone).toBe("ok");
  });

  it("kreditert", () => {
    expect(fakturaVisning(101, status(f({ kreditert: true, heltKreditert: true })), IDAG)).toMatchObject({ tone: "advar", tekst: "Faktura 5001 er kreditert" });
  });

  it("sletta i Tripletex", () => {
    const s: Ordrestatus = { fakturaer: new Map(), slettet: new Set([101]) };
    expect(fakturaVisning(101, s, IDAG)).toMatchObject({ tone: "feil", tekst: "Ordren finnes ikke lenger i Tripletex" });
  });
});

describe("skuldarar", () => {
  const grunnlag = [
    { id: "a", invoice_number: 1, customer_name: "Bygg AS" },
    { id: "b", invoice_number: 2, customer_name: "Bygg AS" },
    { id: "c", invoice_number: 3, customer_name: "Rør AS" },
    { id: "d", invoice_number: 4, customer_name: "Betalt AS" },
    { id: "e", invoice_number: 5, customer_name: "Ingen ordre AS" },
  ];
  const ordre: Record<string, number> = { a: 1, b: 2, c: 3, d: 4 };
  const s = status(
    f({ ordreId: 1, utestaaende: 1000, forfall: "2026-12-10" }),
    f({ ordreId: 2, utestaaende: 200, forfall: "2026-11-01", purring: { type: "REMINDER", dato: null } }),
    f({ ordreId: 3, utestaaende: 5000, forfall: "2026-12-20" }),
    f({ ordreId: 4, utestaaende: 0 }),
  );

  it("summerer per kunde, mest forfalt først, og hoppar over betalte", () => {
    const r = skuldarar(grunnlag, (id) => ordre[id], s, IDAG);
    expect(r.map((k) => [k.kunde, k.grunnlag, k.utestaaende, k.forfalt, k.eldsteForfall, k.purra])).toEqual([
      ["Bygg AS", [1, 2], 1200, 200, "2026-11-01", true],
      ["Rør AS", [3], 5000, 0, "2026-12-20", false],
    ]);
  });
});

describe("lesSvar", () => {
  it("ikkje sett opp blir null", () => {
    expect(lesSvar({ fakturaer: null, grunn: "ikke satt opp" })).toBeNull();
  });

  it("kastar på noko uventa", () => {
    expect(() => lesSvar({ feil: "x" })).toThrow();
  });

  it("heltKreditert krev kreditert", () => {
    const r = lesSvar({ fakturaer: [{ ordreId: 1, kreditert: false, heltKreditert: true }], slettet: [2, "x"] })!;
    expect(r.fakturaer.get(1)?.heltKreditert).toBe(false);
    expect([...r.slettet!]).toEqual([2]);
  });
});
