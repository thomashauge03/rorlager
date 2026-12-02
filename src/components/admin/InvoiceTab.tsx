// Fakturagrunnlag: samlar ufakturerte bestillingar for éin kunde i ein periode,
// og lagar eit PDF-grunnlag som kan sendast vidare til rekneskapen.

import { useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  ArrowLeft,
  Check,
  ChevronRight,
  Eye,
  FileDown,
  Loader2,
  RefreshCw,
  RotateCcw,
  TriangleAlert,
} from "lucide-react";

import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  AlertDialogTrigger,
} from "@/components/ui/alert-dialog";

import { TripletexRad } from "@/components/admin/TripletexRad";
import { useToast } from "@/hooks/use-toast";
import { fakturadetaljar, fakturakunde } from "@/lib/fakturakunde";
import { isoDate, kr, krShort, num, pipeLabel, shortDate } from "@/lib/format";
import { QK, createInvoice, deleteInvoice, fetchInvoices, fetchOrders } from "@/lib/orders";
import {
  buildInvoicePDF,
  downloadInvoicePDF,
  invoiceFilnavn,
  invoicePdfBase64,
  type InvoiceDoc,
  type InvoiceOptions,
} from "@/lib/invoice-pdf";
import type { CompanyInfo } from "@/lib/order-pdf";
import { useSettings } from "@/lib/settings";
import {
  QK_TRIPLETEX,
  erInterntGrunnlag,
  fetchTripletexKo,
  forklarSvar,
  leggVedPdf,
  sendTilTripletex,
  tripletexKontrollert,
  visTripletex,
  type TripletexSvar,
} from "@/lib/tripletex";
import { QK_TRIPLETEX_FAKTURA, fakturaVisning, hentFakturastatus, idagNorsk, skuldarar } from "@/lib/tripletex-faktura";
import type { OrderWithLines, PipeInvoiceRow, PipePublicSettingsRow } from "@/lib/types";

/** Bestillingar er tidsstempla, men perioden er datoar – lokal dato, ikkje UTC. */
const orderDay = (o: OrderWithLines) => isoDate(new Date(o.created_at));

/** Ei linje utan pris kan ikkje summerast, og må seiast frå om */
const missingPrice = (l: { unit_price: number | null; line_total: number | null }) =>
  l.unit_price === null || l.unit_price === undefined || l.line_total === null || l.line_total === undefined;

// Den offentlege innstillingsrada held: fakturagrunnlaget treng firmainfo og
// mva-satsen, aldri påslaget.
const companyFrom = (s: PipePublicSettingsRow): CompanyInfo => ({
  name: s?.company_name || "Hauge Maskin AS",
  orgNumber: s?.org_number ?? null,
  address: s?.address ?? null,
  phone: s?.phone ?? null,
  email: s?.email ?? null,
});

/** Bestillingane slik PDF-en vil ha dei */
const toPdfOrders = (orders: OrderWithLines[]) =>
  [...orders]
    .sort((a, b) => a.created_at.localeCompare(b.created_at))
    .map((o) => ({
      order_number: o.order_number,
      created_at: o.created_at,
      project: o.project,
      comment: o.comment,
      signature: o.signature,
      lines: o.lines ?? [],
    }));

type CustomerGroup = {
  key: string;
  name: string;
  /** Org.nr. eller fakturaadresse, så to kundar med same namn kan skiljast */
  detaljar: string[];
  orders: number;
  from: string;
  to: string;
  total: number;
};

export function InvoiceTab() {
  const { toast } = useToast();
  const qc = useQueryClient();
  const { data: settings } = useSettings();

  const [customerKey, setCustomerKey] = useState<string | null>(null);
  const [customerName, setCustomerName] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [excluded, setExcluded] = useState<string[]>([]);
  const [note, setNote] = useState("");

  // Prisar er av som standard: grunnlaget kan hamne hos kunden, og då skal
  // beløpa vere eit medvite val og ikkje noko som følgjer med av vane.
  const [showPrices, setShowPrices] = useState(true);
  const [showSignatures, setShowSignatures] = useState(true);
  const [showProject, setShowProject] = useState(true);
  const [showOrderNumbers, setShowOrderNumbers] = useState(true);
  const pdfOptions = { showPrices, showSignatures, showProject, showOrderNumbers };

  const uninvoiced = useQuery({
    // Under QK.orders slik at ei vanleg invalidering av bestillingane treffer her òg
    queryKey: [...QK.orders, "ufakturert"],
    queryFn: () => fetchOrders({ onlyUninvoiced: true }),
  });

  const invoices = useQuery({ queryKey: QK.invoices, queryFn: fetchInvoices });

  // Før migrasjonen finst ikkje tabellen. Då er det ingen Tripletex-linjer, og resten av fana står som før
  const tripletexKo = useQuery({ queryKey: QK_TRIPLETEX.ko, queryFn: fetchTripletexKo, retry: false });

  // Vegen tilbake: fakturert, betalt, forfalt. Berre når minst éin ordre finst i Tripletex
  const harOrdrar = [...(tripletexKo.data?.values() ?? [])].some((k) => !!k.tripletex_ordre_id);
  const fakturastatus = useQuery({
    queryKey: QK_TRIPLETEX_FAKTURA,
    queryFn: hentFakturastatus,
    enabled: harOrdrar,
    retry: false,
    staleTime: 5 * 60_000,
    refetchOnWindowFocus: false,
  });
  const idag = idagNorsk();
  const skuld = useMemo(
    () =>
      fakturastatus.data
        ? skuldarar(invoices.data ?? [], (id) => tripletexKo.data?.get(id)?.tripletex_ordre_id, fakturastatus.data, idag)
        : [],
    [fakturastatus.data, invoices.data, tripletexKo.data, idag],
  );

  // Ei bestilling som ventar, eller som er avvist, har ingen rør på seg å
  // fakturere. Basen nektar henne uansett (pipe_create_invoice); her blir ho
  // ikkje ein gong vist. Før migrasjonen er feltet undefined, og då er alt uttak.
  const orders = (uninvoiced.data ?? []).filter((o) => o.stock_drawn_at !== null && o.status !== "avvist");

  /* ---------------- Steg 1: kundane som har noko å fakturere ---------------- */

  const customers = useMemo<CustomerGroup[]>(() => {
    const seen = new Map<string, CustomerGroup>();
    orders.forEach((o) => {
      const kunde = fakturakunde(o);
      const key = kunde.key;
      if (!key) return;
      const day = orderDay(o);
      const prev = seen.get(key);
      const sum = (o.lines ?? []).reduce((acc, l) => acc + (l.line_total ?? 0), 0);
      if (!prev) {
        seen.set(key, { key, name: kunde.namn, detaljar: kunde.detaljar, orders: 1, from: day, to: day, total: sum });
        return;
      }
      prev.orders += 1;
      prev.total += sum;
      if (day < prev.from) prev.from = day;
      if (day > prev.to) prev.to = day;
    });
    return [...seen.values()].sort((a, b) => b.orders - a.orders || a.name.localeCompare(b.name, "nb"));
  }, [orders]);

  const chooseCustomer = (c: CustomerGroup) => {
    setCustomerKey(c.key);
    setCustomerName(c.name);
    // Standardperioden er heile spennet kunden har ufakturert – då slepp ein
    // å oppdage i etterkant at ei gammal bestilling fall utanfor
    setFrom(c.from);
    setTo(c.to);
    setExcluded([]);
    setNote("");
  };

  const resetCustomer = () => {
    setCustomerKey(null);
    setCustomerName("");
    setExcluded([]);
  };

  /* ---------------- Steg 2: bestillingane i perioden ---------------- */

  const candidates = useMemo(() => {
    if (!customerKey) return [];
    return orders
      .filter((o) => fakturakunde(o).key === customerKey)
      .filter((o) => {
        const day = orderDay(o);
        return (!from || day >= from) && (!to || day <= to);
      })
      .sort((a, b) => a.created_at.localeCompare(b.created_at));
  }, [orders, customerKey, from, to]);

  const selected = useMemo(
    () => candidates.filter((o) => !excluded.includes(o.id)),
    [candidates, excluded],
  );

  const summary = useMemo(() => {
    const lines = selected.flatMap((o) => o.lines ?? []);
    const perUnit = new Map<string, number>();
    let total = 0;
    let utenPris = 0;
    lines.forEach((l) => {
      perUnit.set(l.unit, (perUnit.get(l.unit) ?? 0) + (l.quantity ?? 0));
      if (missingPrice(l)) utenPris += 1;
      else total += l.line_total ?? 0;
    });
    return {
      lines: lines.length,
      utenPris,
      total: Math.round(total * 100) / 100,
      // Meter og stykk kan ikkje leggjast saman – kvar eining blir summert for seg
      units: [...perUnit.entries()].map(([unit, qty]) => `${num(Math.round(qty * 10000) / 10000)} ${unit}`),
    };
  }, [selected]);

  const toggle = (id: string) =>
    setExcluded((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]));

  const draftDoc = (): InvoiceDoc => ({
    invoice_number: "utkast",
    customer_name: customerName,
    customer_details: fakturadetaljar(selected),
    period_from: from,
    period_to: to,
    total: summary.total,
    orders: toPdfOrders(selected),
    company: companyFrom(settings),
    vatRate: settings?.vat_rate ?? 0,
  });

  /** Opnar PDF-en i ny fane i staden for å laste ned – forhåndsvisinga skal
   *  ikkje fylle nedlastingsmappa med filer ein ikkje ville ha. */
  const preview = () => {
    if (selected.length === 0) return;
    try {
      const url = buildInvoicePDF(draftDoc(), pdfOptions).output("bloburl") as unknown as string;
      const win = window.open(url, "_blank");
      if (!win) {
        toast({
          title: "Nettleseren blokkerte fanen",
          description: "Tillat popup-vinduer for denne siden, eller last ned grunnlaget i stedet.",
          variant: "destructive",
        });
      }
    } catch (e) {
      toast({
        title: "Klarte ikke å lage forhåndsvisningen",
        description: e instanceof Error ? e.message : "Ukjent feil",
        variant: "destructive",
      });
    }
  };

  const create = useMutation({
    mutationFn: async () => {
      // Datofelta kan tømmast av brukaren. Utan denne sperra går tomme datoar
      // rett i basen og kjem tilbake som ein engelsk castfeil.
      if (!from || !to) throw new Error("Både fra- og til-dato må fylles ut.");
      const inv = await createInvoice({
        customer_name: customerName,
        period_from: from,
        period_to: to,
        order_ids: selected.map((o) => o.id),
        total: summary.total,
        note: note.trim() || undefined,
      });
      // Bestillingane blir knytte til grunnlaget i databasen, så PDF-en må
      // byggjast av det vi alt har i handa – etter invalideringa er dei ikkje
      // lenger med i lista over ufakturerte
      const doc: InvoiceDoc = {
        invoice_number: inv.invoice_number,
        customer_name: inv.customer_name,
        customer_details: fakturadetaljar(selected),
        period_from: inv.period_from,
        period_to: inv.period_to,
        total: Number(inv.total ?? summary.total),
        orders: toPdfOrders(selected),
        company: companyFrom(settings),
        vatRate: settings?.vat_rate ?? 0,
      };
      downloadInvoicePDF(doc, pdfOptions);
      // Same PDF og same ordrar som nedlastinga. Uttak til eigne jobbar blir ikkje
      // sende av seg sjølv: admin vel «Internt – felleskonto» på grunnlaget
      const tripletex = erInterntGrunnlag(selected)
        ? null
        : { doc, opts: { ...pdfOptions }, kundeNokkel: customerKey };
      return { inv, tripletex };
    },
    onSuccess: ({ inv, tripletex }) => {
      toast({
        title: `Fakturagrunnlag nr. ${inv.invoice_number}`,
        description: `${selected.length} ${selected.length === 1 ? "bestilling er" : "bestillinger er"} knyttet til grunnlaget. Statusen på dem står som før. PDF-en lastes ned nå.`,
      });
      qc.invalidateQueries({ queryKey: QK.orders });
      qc.invalidateQueries({ queryKey: QK.invoices });
      qc.invalidateQueries({ queryKey: QK_TRIPLETEX.ko });
      resetCustomer();
      // Grunnlaget er laga, same kva Tripletex svarar. Køen hugsar det som ikkje kom fram
      if (tripletex) void sendOgVis(inv, tripletex.doc, tripletex.opts, { kundeNokkel: tripletex.kundeNokkel });
    },
    onError: (e: unknown) =>
      toast({
        title: "Grunnlaget ble ikke laget",
        description: e instanceof Error ? e.message : "Ukjent feil",
        variant: "destructive",
      }),
  });

  /* ---------------- Tidlegare grunnlag ---------------- */

  const [busyInvoice, setBusyInvoice] = useState<string | null>(null);
  const [tripletexBusy, setTripletexBusy] = useState<string | null>(null);
  /** Grunnlaget som må stadfestast før det blir sendt: bestillingane stod på eit angra grunnlag med ordre */
  const [overlapp, setOverlapp] = useState<{ inv: PipeInvoiceRow; grunnlag: number[]; kundenr?: number; intern?: boolean } | null>(null);

  /**
   * Bestillingane og PDF-dokumentet til eit lagra grunnlag. Fakturerte bestillingar
   * ligg ikkje i lista over ufakturerte, så dei må hentast på nytt – rett på
   * invoice_id. Å hente alt og plukke ut gav «fant ingen» på gamle grunnlag så
   * snart det var over 1000 ordrar.
   */
  const byggDoc = async (inv: PipeInvoiceRow): Promise<{ doc: InvoiceDoc; rows: OrderWithLines[] }> => {
    const rows = await fetchOrders({ invoiceId: inv.id });
    if (rows.length === 0) throw new Error("Grunnlaget peker ikke lenger på noen bestillinger.");
    return {
      rows,
      doc: {
        invoice_number: inv.invoice_number,
        customer_name: inv.customer_name,
        customer_details: fakturadetaljar(rows),
        period_from: inv.period_from,
        period_to: inv.period_to,
        total: Number(inv.total ?? 0),
        orders: toPdfOrders(rows),
        company: companyFrom(settings),
        vatRate: settings?.vat_rate ?? 0,
      },
    };
  };

  const rebuild = async (inv: PipeInvoiceRow) => {
    setBusyInvoice(inv.id);
    try {
      downloadInvoicePDF((await byggDoc(inv)).doc, pdfOptions);
    } catch (e) {
      toast({
        title: "Klarte ikke å lage PDF-en",
        description: e instanceof Error ? e.message : "Ukjent feil",
        variant: "destructive",
      });
    } finally {
      setBusyInvoice(null);
    }
  };

  /* ---------------- Tripletex ---------------- */

  const visSvar = (inv: PipeInvoiceRow, s: TripletexSvar, val: { kundenr?: number; intern?: boolean }) => {
    if (s.grunn === "overlapp") {
      setOverlapp({ inv, grunnlag: s.grunnlag ?? [], ...val });
      return;
    }
    const t = forklarSvar(s);
    if (t) toast({ title: `Grunnlag nr. ${inv.invoice_number}: ${t.tittel}`, description: t.tekst, variant: t.feil ? "destructive" : undefined });
  };

  /** Sender grunnlaget med PDF-en. Feil blir viste, aldri kasta: grunnlaget står uansett */
  const sendOgVis = async (
    inv: PipeInvoiceRow,
    doc: InvoiceDoc,
    opts: InvoiceOptions,
    val: { kundeNokkel: string | null; kundenr?: number; intern?: boolean; overlappBekreftet?: boolean },
  ) => {
    setTripletexBusy(inv.id);
    try {
      const s = await sendTilTripletex({
        invoiceId: inv.id,
        pdf: invoicePdfBase64(doc, opts),
        filnavn: invoiceFilnavn(doc, opts),
        ...val,
      });
      visSvar(inv, s, { kundenr: val.kundenr, intern: val.intern });
    } catch (e) {
      toast({
        title: `Grunnlag nr. ${inv.invoice_number} ble ikke sendt til Tripletex`,
        description: e instanceof Error ? e.message : "Ukjent feil",
        variant: "destructive",
      });
    } finally {
      setTripletexBusy(null);
      qc.invalidateQueries({ queryKey: QK_TRIPLETEX.ko });
    }
  };

  const sendFraLista = async (inv: PipeInvoiceRow, val: { kundenr?: number; intern?: boolean; overlappBekreftet?: boolean }) => {
    setTripletexBusy(inv.id);
    try {
      const { doc, rows } = await byggDoc(inv);
      await sendOgVis(inv, doc, pdfOptions, { kundeNokkel: fakturakunde(rows[0]).key || null, ...val });
    } catch (e) {
      setTripletexBusy(null);
      toast({ title: "Klarte ikke å lage PDF-en", description: e instanceof Error ? e.message : "Ukjent feil", variant: "destructive" });
    }
  };

  const leggVed = async (inv: PipeInvoiceRow, overta: boolean) => {
    setTripletexBusy(inv.id);
    try {
      const { doc } = await byggDoc(inv);
      const s = await leggVedPdf({
        invoiceId: inv.id,
        pdf: invoicePdfBase64(doc, pdfOptions),
        filnavn: invoiceFilnavn(doc, pdfOptions),
        overta,
      });
      visSvar(inv, s, {});
    } catch (e) {
      toast({ title: "PDF-en ble ikke lagt ved", description: e instanceof Error ? e.message : "Ukjent feil", variant: "destructive" });
    } finally {
      setTripletexBusy(null);
      qc.invalidateQueries({ queryKey: QK_TRIPLETEX.ko });
    }
  };

  const kontrollert = async (inv: PipeInvoiceRow, fant: boolean) => {
    setTripletexBusy(inv.id);
    try {
      await tripletexKontrollert(inv.id, fant);
      toast({
        title: fant ? "Merket som funnet i Tripletex" : "Klar til å sendes på nytt",
        description: fant ? "Grunnlaget blir aldri sendt igjen." : "Trykk «Send til Tripletex» når du er klar.",
      });
    } catch (e) {
      toast({ title: "Klarte ikke å lagre kontrollen", description: e instanceof Error ? e.message : "Ukjent feil", variant: "destructive" });
    } finally {
      setTripletexBusy(null);
      qc.invalidateQueries({ queryKey: QK_TRIPLETEX.ko });
    }
  };

  const remove = useMutation({
    mutationFn: (id: string) => deleteInvoice(id),
    onSuccess: () => {
      toast({
        title: "Grunnlaget er angret",
        description:
          "Bestillingene er løst fra grunnlaget og er ufakturerte igjen. Statusen på dem er uendret.",
      });
      qc.invalidateQueries({ queryKey: QK.orders });
      qc.invalidateQueries({ queryKey: QK.invoices });
    },
    onError: (e: unknown) =>
      toast({
        title: "Klarte ikke å angre grunnlaget",
        description: e instanceof Error ? e.message : "Ukjent feil",
        variant: "destructive",
      }),
  });

  /* ---------------- Visning ---------------- */

  const pdfToggles: { id: string; label: string; hint: string; value: boolean; set: (v: boolean) => void }[] = [
    {
      id: "pdf-priser",
      label: "Vis priser og sum",
      hint: "På som standard – grunnlaget skal til regnskapet. Ta den av hvis kunden bare skal ha en oversikt over hva som er hentet. Mva kommer med hvis satsen er satt under Innstillinger.",
      value: showPrices,
      set: setShowPrices,
    },
    {
      id: "pdf-signaturer",
      label: "Vis signaturer",
      hint: "Kvitteringen på at rørene faktisk ble hentet. Gjør filen større.",
      value: showSignatures,
      set: setShowSignatures,
    },
    {
      id: "pdf-prosjekt",
      label: "Vis prosjekt",
      hint: "Prosjektet kunden oppga, over hver bestilling.",
      value: showProject,
      set: setShowProject,
    },
    {
      id: "pdf-ordrenr",
      label: "Vis ordrenummer",
      hint: "Gjør det lett å slå opp en enkelt bestilling i etterkant.",
      value: showOrderNumbers,
      set: setShowOrderNumbers,
    },
  ];

  return (
    <div className="space-y-4 animate-fade-in">
      <Card className="hm-card">
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Nytt fakturagrunnlag</CardTitle>
          <p className="text-sm text-muted-foreground">
            Samler alle ufakturerte bestillinger for én kunde i en periode, og laster ned PDF-en med en gang.
            Bestillingene blir knyttet til grunnlaget – status og lager blir ikke rørt.
          </p>
        </CardHeader>

        <CardContent className="space-y-4">
          {uninvoiced.isLoading ? (
            <div className="space-y-2">
              <Skeleton className="h-14 w-full" />
              <Skeleton className="h-14 w-full" />
              <Skeleton className="h-14 w-full" />
            </div>
          ) : uninvoiced.isError ? (
            <div className="rounded-lg border border-destructive/50 bg-destructive/10 px-3 py-3">
              <p className="text-sm text-destructive-ink">
                {uninvoiced.error instanceof Error
                  ? uninvoiced.error.message
                  : "Klarte ikke å hente bestillingene."}
              </p>
              <Button variant="outline" size="sm" className="mt-2" onClick={() => uninvoiced.refetch()}>
                Prøv igjen
              </Button>
            </div>
          ) : !customerKey ? (
            /* ---- Steg 1 ---- */
            <div className="space-y-2">
              <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                Steg 1 · Velg kunde
              </p>
              {customers.length === 0 ? (
                <p className="text-sm text-muted-foreground">
                  Alle bestillinger er fakturert. Nye uttak dukker opp her med en gang de kommer inn.
                </p>
              ) : (
                <div className="divide-y divide-border rounded-lg border border-border overflow-hidden">
                  {customers.map((c) => (
                    <button
                      key={c.key}
                      type="button"
                      onClick={() => chooseCustomer(c)}
                      className="flex w-full items-center gap-3 px-3 py-3 text-left transition-colors hover:bg-muted/50"
                    >
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-sm font-semibold text-foreground">{c.name}</span>
                        {c.detaljar.map((d) => (
                          <span key={d} className="block truncate text-xs text-muted-foreground">
                            {d}
                          </span>
                        ))}
                        <span className="block text-xs text-muted-foreground tabular">
                          {c.orders} {c.orders === 1 ? "bestilling" : "bestillinger"} ·{" "}
                          {shortDate(c.from)}–{shortDate(c.to)}
                        </span>
                      </span>
                      <span className="shrink-0 text-sm font-semibold text-foreground tabular">
                        {krShort(c.total)} kr
                      </span>
                      <ChevronRight className="h-4 w-4 shrink-0 text-muted-foreground" aria-hidden="true" />
                    </button>
                  ))}
                </div>
              )}
            </div>
          ) : (
            /* ---- Steg 2 ---- */
            <div className="space-y-4">
              <div className="flex items-center gap-3">
                <Button
                  variant="ghost"
                  size="sm"
                  className="shrink-0 px-2"
                  onClick={resetCustomer}
                  aria-label="Bytt kunde"
                >
                  <ArrowLeft className="mr-1 h-4 w-4" aria-hidden="true" />
                  Bytt kunde
                </Button>
                <p className="min-w-0 flex-1 truncate text-sm font-semibold text-foreground">{customerName}</p>
              </div>

              <div className="flex flex-wrap gap-3">
                <div className="min-w-[9rem] flex-1 space-y-1.5">
                  <Label htmlFor="faktura-fra">Fra dato</Label>
                  <Input
                    id="faktura-fra"
                    type="date"
                    className="h-11 dark:[color-scheme:dark]"
                    value={from}
                    onChange={(e) => setFrom(e.target.value)}
                  />
                </div>
                <div className="min-w-[9rem] flex-1 space-y-1.5">
                  <Label htmlFor="faktura-til">Til dato</Label>
                  <Input
                    id="faktura-til"
                    type="date"
                    className="h-11 dark:[color-scheme:dark]"
                    value={to}
                    onChange={(e) => setTo(e.target.value)}
                  />
                </div>
              </div>

              {!from || !to ? (
                <p className="text-sm text-warning-ink">
                  Både fra- og til-dato må fylles ut før du kan opprette grunnlaget.
                </p>
              ) : null}

              {candidates.length === 0 ? (
                <p className="text-sm text-muted-foreground">
                  Ingen ufakturerte bestillinger for {customerName} i denne perioden.
                </p>
              ) : (
                <>
                  <div className="flex items-center justify-between gap-2">
                    <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                      Steg 2 · Hva skal med
                    </p>
                    <Button
                      variant="ghost"
                      size="sm"
                      onClick={() =>
                        setExcluded(excluded.length === 0 ? candidates.map((o) => o.id) : [])
                      }
                    >
                      {excluded.length === 0 ? "Fjern alle" : "Velg alle"}
                    </Button>
                  </div>

                  <div className="divide-y divide-border rounded-lg border border-border overflow-hidden">
                    {candidates.map((o) => {
                      const on = !excluded.includes(o.id);
                      const lines = o.lines ?? [];
                      const sum = lines.reduce((acc, l) => acc + (l.line_total ?? 0), 0);
                      const mangler = lines.some(missingPrice);
                      return (
                        <label
                          key={o.id}
                          className="flex cursor-pointer items-start gap-3 px-3 py-2.5 transition-colors hover:bg-muted/40"
                        >
                          <Checkbox
                            className="mt-0.5"
                            checked={on}
                            onCheckedChange={() => toggle(o.id)}
                            aria-label={`Ta med bestilling nummer ${o.order_number}`}
                          />
                          <div className="min-w-0 flex-1">
                            <p className="text-sm font-semibold text-foreground tabular">
                              #{o.order_number}
                              <span className="ml-2 font-normal text-muted-foreground">
                                {shortDate(o.created_at)}
                              </span>
                            </p>
                            <p className="truncate text-xs text-muted-foreground">
                              {lines.length === 0
                                ? "Ingen linjer"
                                : lines
                                    .map((l) => `${pipeLabel(l.name, l.dimension)} ${num(l.quantity)} ${l.unit}`)
                                    .join(" · ")}
                            </p>
                            {o.project ? (
                              <p className="truncate text-xs text-muted-foreground">Prosjekt: {o.project}</p>
                            ) : null}
                          </div>
                          <span
                            className={`shrink-0 text-sm font-semibold tabular ${
                              mangler ? "text-warning-ink" : "text-foreground"
                            }`}
                          >
                            {krShort(sum)} kr
                          </span>
                        </label>
                      );
                    })}
                  </div>

                  {summary.utenPris > 0 && (
                    <div className="flex gap-2.5 rounded-lg border border-warning/60 bg-warning/10 px-3 py-2.5">
                      <TriangleAlert className="mt-0.5 h-4 w-4 shrink-0 text-warning-ink" aria-hidden="true" />
                      {/* Basen nektar grunnlaget så lenge ei linje manglar pris: etterpå
                          kan ho ikkje prisast, og beløpet ville vore tapt. */}
                      <p className="text-sm text-warning-ink">
                        {summary.utenPris} {summary.utenPris === 1 ? "linje mangler" : "linjer mangler"} pris. Sett
                        prisen på linja i Bestillinger («Pris mangler – sett pris»), eller fjern haken på bestillingen,
                        før grunnlaget kan lages.
                      </p>
                    </div>
                  )}

                  <div className="rounded-lg border border-border bg-muted/30 px-3 py-3">
                    <div className="flex flex-wrap items-end justify-between gap-3">
                      <div>
                        <p className="text-xs text-muted-foreground">
                          {selected.length} av {candidates.length}{" "}
                          {candidates.length === 1 ? "bestilling" : "bestillinger"} · {summary.lines}{" "}
                          {summary.lines === 1 ? "linje" : "linjer"}
                          {summary.units.length > 0 && ` · ${summary.units.join("  ")}`}
                        </p>
                        <p className="text-2xl font-bold text-primary tabular">{kr(summary.total)} kr</p>
                      </div>
                    </div>
                  </div>

                  <div className="space-y-2.5 rounded-lg border border-border p-3">
                    <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                      Hva skal stå på PDF-en
                    </p>
                    {pdfToggles.map((t) => (
                      <label key={t.id} className="flex cursor-pointer items-start gap-2.5">
                        <Checkbox
                          id={t.id}
                          className="mt-0.5"
                          checked={t.value}
                          onCheckedChange={(v) => t.set(v === true)}
                        />
                        <span className="text-sm">
                          <span className="text-foreground">{t.label}</span>
                          <span className="block text-xs text-muted-foreground">{t.hint}</span>
                        </span>
                      </label>
                    ))}
                  </div>

                  <div className="space-y-1.5">
                    <Label htmlFor="faktura-notat">Notat på grunnlaget (valgfritt)</Label>
                    <Input
                      id="faktura-notat"
                      className="h-11"
                      placeholder="For eksempel referanse eller bestillingsnummer"
                      value={note}
                      onChange={(e) => setNote(e.target.value)}
                    />
                  </div>

                  <div className="flex flex-wrap gap-2">
                    <Button
                      variant="outline"
                      className="h-11"
                      onClick={preview}
                      disabled={selected.length === 0}
                    >
                      <Eye className="mr-2 h-4 w-4" aria-hidden="true" />
                      Forhåndsvis PDF
                    </Button>
                    <Button
                      className="h-11 flex-1 sm:flex-none"
                      onClick={() => create.mutate()}
                      disabled={selected.length === 0 || !from || !to || summary.utenPris > 0 || create.isPending}
                    >
                      {create.isPending ? (
                        <Loader2 className="mr-2 h-4 w-4 animate-spin" aria-hidden="true" />
                      ) : (
                        <Check className="mr-2 h-4 w-4" aria-hidden="true" />
                      )}
                      Opprett fakturagrunnlag
                    </Button>
                  </div>
                </>
              )}
            </div>
          )}
        </CardContent>
      </Card>

      {harOrdrar ? (
        <Card className="hm-card">
          <CardHeader className="pb-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <CardTitle className="text-base">Utestående i Tripletex</CardTitle>
              <Button
                size="sm"
                variant="outline"
                className="h-9"
                disabled={fakturastatus.isFetching}
                onClick={() => void fakturastatus.refetch()}
              >
                {fakturastatus.isFetching ? (
                  <Loader2 className="mr-1.5 h-4 w-4 animate-spin" aria-hidden="true" />
                ) : (
                  <RefreshCw className="mr-1.5 h-4 w-4" aria-hidden="true" />
                )}
                Hent status
              </Button>
            </div>
            <p className="text-sm text-muted-foreground">
              Fakturaene som er laget i Tripletex fra grunnlagene her, med det som ikke er betalt ennå.
              {fakturastatus.dataUpdatedAt ? ` Hentet ${new Date(fakturastatus.dataUpdatedAt).toLocaleTimeString("nb-NO", { hour: "2-digit", minute: "2-digit" })}.` : ""}
            </p>
          </CardHeader>
          <CardContent>
            {fakturastatus.isLoading ? (
              <Skeleton className="h-12 w-full" />
            ) : fakturastatus.isError ? (
              <p className="text-sm text-destructive-ink">
                {fakturastatus.error instanceof Error ? fakturastatus.error.message : "Fikk ikke lest fakturastatusen."}
              </p>
            ) : fakturastatus.data === null ? (
              <p className="text-sm text-muted-foreground">Tripletex-nøkkelen er ikke lagt inn i Supabase.</p>
            ) : skuld.length === 0 ? (
              <p className="text-sm text-muted-foreground">Ingen utestående fakturaer fra grunnlagene her.</p>
            ) : (
              <div className="space-y-3">
                <p className="text-sm text-foreground tabular">
                  Totalt utestående <span className="font-semibold">{kr(skuld.reduce((s, k) => s + k.utestaaende, 0))} kr</span>
                  {skuld.some((k) => k.forfalt > 0) ? (
                    <>
                      {" · "}
                      <span className="font-semibold text-warning-ink">
                        forfalt {kr(skuld.reduce((s, k) => s + k.forfalt, 0))} kr
                      </span>
                    </>
                  ) : null}
                </p>
                <div className="divide-y divide-border rounded-lg border border-border">
                  {skuld.map((k) => (
                    <div key={k.kunde} className="flex flex-wrap items-center gap-3 px-3 py-2">
                      <div className="min-w-[9rem] flex-1">
                        <p className="truncate text-sm text-foreground">{k.kunde}</p>
                        <p className="text-xs text-muted-foreground tabular">
                          Grunnlag nr. {k.grunnlag.join(", ")}
                          {k.eldsteForfall ? ` · eldste forfall ${shortDate(k.eldsteForfall)}` : ""}
                          {k.purra ? " · purret" : ""}
                        </p>
                      </div>
                      <div className="shrink-0 text-right tabular">
                        <p className="text-sm font-semibold text-foreground">{kr(k.utestaaende)} kr</p>
                        {k.forfalt > 0 ? <p className="text-xs font-semibold text-warning-ink">forfalt {kr(k.forfalt)} kr</p> : null}
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            )}
          </CardContent>
        </Card>
      ) : null}

      <Card className="hm-card">
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Tidligere grunnlag</CardTitle>
        </CardHeader>
        <CardContent>
          {invoices.isLoading ? (
            <div className="space-y-2">
              <Skeleton className="h-12 w-full" />
              <Skeleton className="h-12 w-full" />
            </div>
          ) : invoices.isError ? (
            <p className="text-sm text-destructive-ink">
              {invoices.error instanceof Error ? invoices.error.message : "Klarte ikke å hente grunnlagene."}
            </p>
          ) : (invoices.data ?? []).length === 0 ? (
            <p className="text-sm text-muted-foreground">Ingen fakturagrunnlag er laget ennå.</p>
          ) : (
            <div className="divide-y divide-border rounded-lg border border-border overflow-hidden">
              {(invoices.data ?? []).map((inv) => {
                const ko = tripletexKo.data?.get(inv.id);
                const harOrdre = ko ? visTripletex(ko).harOrdre : false;
                return (
                <div key={inv.id} className="flex flex-wrap items-center gap-3 px-3 py-2.5">
                  <span className="w-12 shrink-0 text-sm font-semibold text-foreground tabular">
                    #{inv.invoice_number}
                  </span>
                  <div className="min-w-[9rem] flex-1">
                    <p className="truncate text-sm text-foreground">{inv.customer_name}</p>
                    <p className="text-xs text-muted-foreground tabular">
                      {shortDate(inv.period_from)}–{shortDate(inv.period_to)} · laget {shortDate(inv.created_at)}
                      {inv.note ? ` · ${inv.note}` : ""}
                    </p>
                  </div>
                  <span className="shrink-0 text-sm font-semibold text-foreground tabular">
                    {krShort(inv.total)} kr
                  </span>
                  <Button
                    size="icon"
                    variant="ghost"
                    className="shrink-0"
                    aria-label={`Last ned PDF for grunnlag nummer ${inv.invoice_number} på nytt`}
                    disabled={busyInvoice === inv.id}
                    onClick={() => rebuild(inv)}
                  >
                    {busyInvoice === inv.id ? (
                      <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                    ) : (
                      <FileDown className="h-4 w-4" aria-hidden="true" />
                    )}
                  </Button>

                  <AlertDialog>
                    <AlertDialogTrigger asChild>
                      <Button
                        size="icon"
                        variant="ghost"
                        className="shrink-0"
                        aria-label={`Angre grunnlag nummer ${inv.invoice_number}`}
                      >
                        <RotateCcw className="h-4 w-4 text-destructive-ink" aria-hidden="true" />
                      </Button>
                    </AlertDialogTrigger>
                    <AlertDialogContent>
                      <AlertDialogHeader>
                        <AlertDialogTitle>Angre grunnlag nr. {inv.invoice_number}?</AlertDialogTitle>
                        <AlertDialogDescription>
                          Bestillingene til {inv.customer_name} blir løst fra grunnlaget og er ufakturerte igjen,
                          så de dukker opp på nytt neste gang du lager et grunnlag. Statusen på bestillingene
                          står som den er, og lageret blir ikke rørt. Selve PDF-en du allerede har lastet ned
                          blir ikke slettet.
                        </AlertDialogDescription>
                        {harOrdre ? (
                          <p className="rounded-md border border-warning/60 bg-warning/10 px-3 py-2 text-sm text-warning-ink">
                            Grunnlaget har (eller kan ha) en ordre i Tripletex. Den blir ikke slettet der. Rett eller
                            slett ordren i Tripletex selv, ellers blir kunden fakturert to ganger når bestillingene
                            kommer på et nytt grunnlag.
                          </p>
                        ) : null}
                      </AlertDialogHeader>
                      <AlertDialogFooter>
                        <AlertDialogCancel>Avbryt</AlertDialogCancel>
                        <AlertDialogAction onClick={() => remove.mutate(inv.id)}>Angre</AlertDialogAction>
                      </AlertDialogFooter>
                    </AlertDialogContent>
                  </AlertDialog>

                  {ko ? (
                    <TripletexRad
                      ko={ko}
                      grunnlagNr={inv.invoice_number}
                      opptatt={tripletexBusy === inv.id}
                      faktura={fakturaVisning(ko.tripletex_ordre_id, fakturastatus.data, idag)}
                      onSend={(val) => void sendFraLista(inv, val)}
                      onLeggVed={(overta) => void leggVed(inv, overta)}
                      onKontrollert={(fant) => void kontrollert(inv, fant)}
                    />
                  ) : null}
                </div>
                );
              })}
            </div>
          )}
        </CardContent>
      </Card>

      <AlertDialog open={overlapp !== null} onOpenChange={(open) => !open && setOverlapp(null)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Kan bli fakturert to ganger</AlertDialogTitle>
            <AlertDialogDescription>
              Bestillingene på grunnlag nr. {overlapp?.inv.invoice_number} sto på{" "}
              {overlapp && overlapp.grunnlag.length === 1 ? "grunnlag" : "grunnlagene"} nr.{" "}
              {overlapp?.grunnlag.join(", ")}, som ble angret etter at det kom en ordre i Tripletex. Ingenting er sendt.
              Slett eller rett den gamle ordren i Tripletex først, og send så likevel.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Avbryt</AlertDialogCancel>
            <AlertDialogAction
              onClick={() => {
                if (!overlapp) return;
                const { inv, kundenr, intern } = overlapp;
                setOverlapp(null);
                void sendFraLista(inv, { kundenr, intern, overlappBekreftet: true });
              }}
            >
              Send likevel
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
}
