/**
 * Les kva som har skjedd med ordrane våre i Tripletex: fakturert, betalt,
 * purra, kreditert eller sletta. Berre lesing: sjå faktura.ts.
 */

import { handterFaktura } from "./faktura.ts";

Deno.serve((req: Request) => handterFaktura(req, (namn) => Deno.env.get(namn), (inn, init) => fetch(inn, init)));
