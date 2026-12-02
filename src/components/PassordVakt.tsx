import { useInnloggaEpost, useKravOmNyttPassord } from "@/lib/auth";

/**
 * Kravet om eige passord, over alle rutene.
 *
 * useAuth held vakt på sidene bak innlogginga, men kunde- og hentesidene
 * (/r/…, /kurv, /bestill, /kvittering) brukar han ikkje. Der handlar ein
 * innlogga brukar likevel med si eiga økt, og adminbordet kan setje
 * mellombels passord på kven som helst – også ein «ansatt» som høyrer heime på
 * framsida. Éi vakt her gjer at ei ny side ikkje kan gløyme kravet.
 */
export function PassordVakt() {
  useKravOmNyttPassord(useInnloggaEpost());
  return null;
}
