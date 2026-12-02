-- Hele skjemaet til rørlageret, i den rekkefølgen migrasjonene kjører.
--
-- GENERERT AV scripts/bygg-setup.mjs. Ikke rediger denne filen for hånd –
-- endringen ville forsvunnet ved neste generering, og verre: filen ville igjen
-- kunne si noe annet enn migrasjonene. Legg endringer i en ny migrasjon under
-- supabase/migrations/ og kjør «npm run bygg:setup».
--
-- Filen kan kjøres flere ganger på samme prosjekt uten at noe går tapt: ingen
-- feil, og ingen data borte. Det er ikke en antakelse — scripts/db-test/
-- omkoyring.test.mjs kjører nettopp denne filen to ganger mot en ekte Postgres
-- med lagerbeholdning, justert påslag, egne varer og importerte innkjøpspriser
-- i basen, og sjekker at alt står igjen etterpå.
--
-- Den testen finnes fordi det en gang IKKE var sant: seedingen av katalogen
-- slettet pipe_types, og siden hver fremmednøkkel dit er «on delete set null»,
-- gikk det gjennom uten en eneste feilmelding.
--
-- Bygget fra 51 migrasjoner:
--   20260810100000_rorlager_init.sql
--   20260810100100_rorlager_admins.sql
--   20260810110000_invoice_keeps_status.sql
--   20260810120000_avanse.sql
--   20260810120100_katalog_dahl.sql
--   20260810130000_prisimport.sql
--   20260812090000_tilgangsmodell.sql
--   20260831000000_prisimport_bak_tilgangsvakt.sql
--   20260903090000_prosjekt_tilgang.sql
--   20260903090100_prosjekt_tabellar.sql
--   20260903090200_katalog_utan_innkjopspris.sql
--   20260903091000_epost_utan_store_bokstavar.sql
--   20260903092000_mottaksbilde.sql
--   20260903093000_rolle_og_rekkefolge.sql
--   20260903094000_authenticated_utan_truncate.sql
--   20260903095000_avvik_handtert.sql
--   20260924100000_bestilling_grunnlag.sql
--   20260924100100_bestilling_funksjonar.sql
--   20260924100200_bestilling_epost.sql
--   20260928100000_uttak_pa_brukaren.sql
--   20261012100000_prosjektnummer_fra_smartdok.sql
--   20261013100000_passordbytte.sql
--   20261013110000_annet_forslag.sql
--   20261014100000_ansatt_rolle.sql
--   20261014110000_rett_uttak.sql
--   20261014120000_lagerprosjekt.sql
--   20261014130000_sikring.sql
--   20261014140000_rydding.sql
--   20261014150000_endre_mengde.sql
--   20261014160000_forbruk.sql
--   20261014170000_retur.sql
--   20261014180000_innkjop.sql
--   20261014190000_revisjon.sql
--   20261014200000_ean.sql
--   20261014210000_inventur.sql
--   20261014220000_katalog_telleliste_2025.sql
--   20261014230000_messing_fra_hylla.sql
--   20261014240000_overgang_200x160.sql
--   20261015090000_lopemuffe_wafix_110.sql
--   20261015100000_prisliste_dato.sql
--   20261015110000_pakning_gli_1600.sql
--   20261015120000_dimensjon_fra_namnet.sql
--   20261015130000_fem_fra_hylla.sql
--   20261015140000_dimensjon_resten.sql
--   20261019100000_prishopp.sql
--   20261019110000_avrunding.sql
--   20261019120000_ingen_kontorepost.sql
--   20261019130000_standard_varselgrense.sql
--   20261019140000_hylla_oktober.sql
--   20261028100000_tripletex.sql
--   20261202100000_passordbytte_fra_adminbordet.sql


-- ══════════════════════════════════════════════════════════════════════
-- 20260810100000_rorlager_init.sql
-- ══════════════════════════════════════════════════════════════════════

-- ============================================================================
--  RØRLAGER – grunnskjema
--
--  Kunden skannar ein QR-kode på hylla, legg rør og meter i ei handlekurv og
--  sender inn. Admin ser alt, styrer lageret og lagar fakturagrunnlag.
--
--  Alle tabellar er prefiksa med pipe_ slik at skjemaet kan bu i same
--  Supabase-prosjekt som dei andre appane utan å kollidere.
-- ============================================================================

-- ---------------------------------------------------------------- hjelparar
create or replace function public.pipe_touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- Slug til QR-lenkene: berre a-z, 0-9 og bindestrek, så koden kan stå i ein URL
create or replace function public.pipe_slugify(p_text text)
returns text
language sql
immutable
set search_path = public
as $$
  select nullif(
    trim(both '-' from regexp_replace(
      lower(
        translate(coalesce(p_text, ''),
          'æøåäöüéèêáàâíìîóòôúùûñçÆØÅÄÖÜÉÈÊÁÀÂÍÌÎÓÒÔÚÙÛÑÇ',
          'aoaaouoeeeaaaiiiooouuuncAOAAOUEEEAAAIIIOOOUUUNC')
      ),
      '[^a-z0-9]+', '-', 'g'
    )),
    ''
  );
$$;

-- ------------------------------------------------------------- kategoriar
create table if not exists public.pipe_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  description text,
  color text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------- rørtypar
create table if not exists public.pipe_types (
  id uuid primary key default gen_random_uuid(),
  category_id uuid references public.pipe_categories(id) on delete set null,
  name text not null,
  -- Dimensjonen er eit eige felt fordi same namn finst i mange storleikar,
  -- og lista skal kunne sorterast på dimensjon.
  dimension text,
  sku text unique,
  -- Kortkoden som står i QR-koden: /r/<qr_slug>
  qr_slug text not null unique,
  unit text not null default 'm',
  price numeric,
  cost_price numeric,
  stock numeric not null default 0,
  low_stock_threshold numeric not null default 0,
  location text,
  color text,
  description text,
  -- Sperrar uttak i appen utan å slette historikken
  active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_pipe_types_category on public.pipe_types (category_id);
create index if not exists idx_pipe_types_active on public.pipe_types (active);

drop trigger if exists trg_pipe_types_updated on public.pipe_types;
create trigger trg_pipe_types_updated
  before update on public.pipe_types
  for each row execute function public.pipe_touch_updated_at();

-- ------------------------------------------------------------- bestillingar
create table if not exists public.pipe_orders (
  id uuid primary key default gen_random_uuid(),
  -- Løpenummer for menneske. Hol i serien er greitt – dette er ein
  -- uttaksseddel, ikkje eit rekneskapsbilag med krav om ubroten serie.
  order_number bigserial not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  customer_name text not null,
  customer_phone text,
  customer_email text,
  company text,
  project text,
  comment text,
  -- Signaturen er dokumentasjonen på at røret faktisk blei henta
  signature text,
  status text not null default 'ny' check (status in ('ny', 'behandlet', 'levert', 'avvist')),
  total numeric not null default 0,
  handled_by uuid,
  handled_at timestamptz,
  admin_note text,
  invoice_id uuid
);

create index if not exists idx_pipe_orders_status on public.pipe_orders (status);
create index if not exists idx_pipe_orders_created on public.pipe_orders (created_at desc);
create index if not exists idx_pipe_orders_customer on public.pipe_orders (customer_name);

drop trigger if exists trg_pipe_orders_updated on public.pipe_orders;
create trigger trg_pipe_orders_updated
  before update on public.pipe_orders
  for each row execute function public.pipe_touch_updated_at();

-- ------------------------------------------------------------- ordrelinjer
-- Namn, dimensjon og pris blir kopierte inn på linja med vilje: endrar admin
-- prisen i morgon, skal gårsdagens bestilling framleis vise det som gjaldt då.
create table if not exists public.pipe_order_lines (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.pipe_orders(id) on delete cascade,
  pipe_type_id uuid references public.pipe_types(id) on delete set null,
  name text not null,
  dimension text,
  sku text,
  unit text not null default 'm',
  quantity numeric not null check (quantity > 0),
  unit_price numeric,
  line_total numeric,
  sort_order integer not null default 0
);

create index if not exists idx_pipe_order_lines_order on public.pipe_order_lines (order_id);
create index if not exists idx_pipe_order_lines_type on public.pipe_order_lines (pipe_type_id);

-- ------------------------------------------------------------- lagerlogg
create table if not exists public.pipe_stock_log (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  pipe_type_id uuid references public.pipe_types(id) on delete set null,
  pipe_name text,
  -- Negativt = uttak, positivt = påfyll
  change numeric not null,
  balance_after numeric,
  reason text not null default 'justering',
  order_id uuid,
  note text,
  created_by uuid
);

create index if not exists idx_pipe_stock_log_type on public.pipe_stock_log (pipe_type_id, created_at desc);

-- ------------------------------------------------------------- fakturagrunnlag
create table if not exists public.pipe_invoices (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  invoice_number bigserial not null unique,
  customer_name text not null,
  period_from date not null,
  period_to date not null,
  total numeric not null default 0,
  note text
);

alter table public.pipe_orders
  drop constraint if exists pipe_orders_invoice_fk;
alter table public.pipe_orders
  add constraint pipe_orders_invoice_fk
  foreign key (invoice_id) references public.pipe_invoices(id) on delete set null;

create index if not exists idx_pipe_orders_invoice on public.pipe_orders (invoice_id);

-- ------------------------------------------------------------- innstillingar
-- Éi rad, alltid id = 1. Held firmainfo og brytarane som styrer kundeskjemaet.
create table if not exists public.pipe_settings (
  id integer primary key default 1 check (id = 1),
  company_name text not null default 'Hauge Maskin AS',
  org_number text,
  address text,
  phone text,
  email text,
  intro_text text,
  pickup_note text,
  show_prices boolean not null default true,
  require_phone boolean not null default true,
  require_signature boolean not null default false,
  vat_rate numeric not null default 25,
  updated_at timestamptz not null default now()
);

insert into public.pipe_settings (id) values (1) on conflict (id) do nothing;

drop trigger if exists trg_pipe_settings_updated on public.pipe_settings;
create trigger trg_pipe_settings_updated
  before update on public.pipe_settings
  for each row execute function public.pipe_touch_updated_at();

-- ============================================================================
--  RLS
--
--  Kunden er anonym. Han skal kunne sjå varekatalogen og sende inn ei
--  bestilling, men aldri lese andre sine bestillingar, prisar bakover i tid
--  eller lageret sin historikk. Difor går innsendinga gjennom ein funksjon
--  i staden for eit direkte INSERT.
-- ============================================================================
alter table public.pipe_categories  enable row level security;
alter table public.pipe_types       enable row level security;
alter table public.pipe_orders      enable row level security;
alter table public.pipe_order_lines enable row level security;
alter table public.pipe_stock_log   enable row level security;
alter table public.pipe_invoices    enable row level security;
alter table public.pipe_settings    enable row level security;

-- Katalogen er open lesing – QR-koden skal virke utan innlogging
drop policy if exists "pipe_categories read" on public.pipe_categories;
create policy "pipe_categories read" on public.pipe_categories for select using (true);
drop policy if exists "pipe_categories admin" on public.pipe_categories;
create policy "pipe_categories admin" on public.pipe_categories for all to authenticated using (true) with check (true);

drop policy if exists "pipe_types read" on public.pipe_types;
create policy "pipe_types read" on public.pipe_types for select using (true);
drop policy if exists "pipe_types admin" on public.pipe_types;
create policy "pipe_types admin" on public.pipe_types for all to authenticated using (true) with check (true);

-- Innstillingane styrer kundeskjemaet, så dei må lesast anonymt
drop policy if exists "pipe_settings read" on public.pipe_settings;
create policy "pipe_settings read" on public.pipe_settings for select using (true);
drop policy if exists "pipe_settings admin" on public.pipe_settings;
create policy "pipe_settings admin" on public.pipe_settings for all to authenticated using (true) with check (true);

-- Bestillingar: berre innlogga. Kunden sin eigen kvittering kjem tilbake frå
-- funksjonen som svar, så han treng ikkje lesetilgang.
drop policy if exists "pipe_orders admin" on public.pipe_orders;
create policy "pipe_orders admin" on public.pipe_orders for all to authenticated using (true) with check (true);

drop policy if exists "pipe_order_lines admin" on public.pipe_order_lines;
create policy "pipe_order_lines admin" on public.pipe_order_lines for all to authenticated using (true) with check (true);

drop policy if exists "pipe_stock_log admin" on public.pipe_stock_log;
create policy "pipe_stock_log admin" on public.pipe_stock_log for all to authenticated using (true) with check (true);

drop policy if exists "pipe_invoices admin" on public.pipe_invoices;
create policy "pipe_invoices admin" on public.pipe_invoices for all to authenticated using (true) with check (true);

revoke all on public.pipe_orders      from anon;
revoke all on public.pipe_order_lines from anon;
revoke all on public.pipe_stock_log   from anon;
revoke all on public.pipe_invoices    from anon;
grant select on public.pipe_categories to anon;
grant select on public.pipe_types      to anon;
grant select on public.pipe_settings   to anon;

-- ============================================================================
--  Innsending av bestilling
--
--  Prisar og namn blir henta frå databasen, ikkje frå det klienten sender.
--  Ein kunde som endrar prisen i nettlesaren skal ikkje kunne endre grunnlaget.
-- ============================================================================
create or replace function public.pipe_submit_order(
  p_customer_name text,
  p_lines jsonb,
  p_customer_phone text default null,
  p_customer_email text default null,
  p_company text default null,
  p_project text default null,
  p_comment text default null,
  p_signature text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line jsonb;
  v_type public.pipe_types;
  v_qty numeric;
  v_total numeric := 0;
  v_i integer := 0;
  v_name text;
  v_lines_out jsonb := '[]'::jsonb;
  v_balance numeric;
begin
  v_name := nullif(btrim(coalesce(p_customer_name, '')), '');
  if v_name is null then
    raise exception 'Navn må fylles ut';
  end if;

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Handlekurven er tom';
  end if;

  -- Tak på tal linjer: skjemaet kan ikkje lage så mange, så dette er ei sperre
  -- mot at nokon sender inn tusenvis av linjer rett mot funksjonen.
  if jsonb_array_length(p_lines) > 100 then
    raise exception 'For mange varelinjer';
  end if;

  insert into public.pipe_orders (
    customer_name, customer_phone, customer_email, company, project, comment, signature
  ) values (
    v_name,
    nullif(btrim(coalesce(p_customer_phone, '')), ''),
    nullif(btrim(coalesce(p_customer_email, '')), ''),
    nullif(btrim(coalesce(p_company, '')), ''),
    nullif(btrim(coalesce(p_project, '')), ''),
    nullif(btrim(coalesce(p_comment, '')), ''),
    nullif(p_signature, '')
  )
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_qty := round((v_line ->> 'quantity')::numeric, 2);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;
    if v_qty > 100000 then
      raise exception 'Mengden er urimelig stor';
    end if;

    select * into v_type from public.pipe_types where id = (v_line ->> 'pipe_type_id')::uuid;
    if not found then
      raise exception 'Ukjent rørtype i handlekurven';
    end if;
    if not v_type.active then
      raise exception 'Varen % er ikke tilgjengelig', v_type.name;
    end if;

    v_i := v_i + 1;

    insert into public.pipe_order_lines (
      order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order
    ) values (
      v_order.id, v_type.id, v_type.name, v_type.dimension, v_type.sku, v_type.unit,
      v_qty, v_type.price,
      case when v_type.price is null then null else round(v_type.price * v_qty, 2) end,
      v_i
    );

    if v_type.price is not null then
      v_total := v_total + round(v_type.price * v_qty, 2);
    end if;

    -- Uttaket blir trekt frå med ein gong. Beholdninga får gå i minus:
    -- det er reell informasjon om at nokon har teke meir enn lageret viste.
    update public.pipe_types
      set stock = stock - v_qty
      where id = v_type.id
      returning stock into v_balance;

    insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
    values (v_type.id, v_type.name, -v_qty, v_balance, 'bestilling', v_order.id,
            'Bestilling #' || v_order.order_number);

    v_lines_out := v_lines_out || jsonb_build_object(
      'name', v_type.name,
      'dimension', v_type.dimension,
      'sku', v_type.sku,
      'unit', v_type.unit,
      'quantity', v_qty,
      'unit_price', v_type.price,
      'line_total', case when v_type.price is null then null else round(v_type.price * v_qty, 2) end
    );
  end loop;

  update public.pipe_orders set total = v_total where id = v_order.id returning * into v_order;

  return jsonb_build_object(
    'id', v_order.id,
    'order_number', v_order.order_number,
    'created_at', v_order.created_at,
    'customer_name', v_order.customer_name,
    'company', v_order.company,
    'project', v_order.project,
    'comment', v_order.comment,
    'total', v_order.total,
    'lines', v_lines_out
  );
end;
$$;

revoke all on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text) from public;
grant execute on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text) to anon, authenticated;

-- ============================================================================
--  Lagerjustering (admin)
--  Går gjennom funksjon slik at loggen alltid blir skriven – ein rein UPDATE
--  frå grensesnittet ville lett gløymt han.
-- ============================================================================
create or replace function public.pipe_adjust_stock(
  p_pipe_type_id uuid,
  p_change numeric,
  p_reason text default 'justering',
  p_note text default null
)
returns numeric
language plpgsql
security definer
set search_path = public
as $$
declare
  v_balance numeric;
  v_name text;
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;
  if p_change is null or p_change = 0 then
    raise exception 'Endringen må være forskjellig fra null';
  end if;

  update public.pipe_types
    set stock = stock + p_change
    where id = p_pipe_type_id
    returning stock, name into v_balance, v_name;

  if not found then
    raise exception 'Ukjent rørtype';
  end if;

  insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note, created_by)
  values (p_pipe_type_id, v_name, p_change, v_balance, coalesce(p_reason, 'justering'), p_note, auth.uid());

  return v_balance;
end;
$$;

revoke all on function public.pipe_adjust_stock(uuid, numeric, text, text) from public, anon;
grant execute on function public.pipe_adjust_stock(uuid, numeric, text, text) to authenticated;

-- Set beholdninga til ein eksakt verdi (opptelling). Loggar differansen.
create or replace function public.pipe_set_stock(
  p_pipe_type_id uuid,
  p_stock numeric,
  p_note text default null
)
returns numeric
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old numeric;
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;

  select stock into v_old from public.pipe_types where id = p_pipe_type_id;
  if not found then
    raise exception 'Ukjent rørtype';
  end if;

  if v_old = p_stock then
    return v_old;
  end if;

  return public.pipe_adjust_stock(p_pipe_type_id, p_stock - v_old, 'opptelling', p_note);
end;
$$;

revoke all on function public.pipe_set_stock(uuid, numeric, text) from public, anon;
grant execute on function public.pipe_set_stock(uuid, numeric, text) to authenticated;

-- ============================================================================
--  Sletting av bestilling: rørene skal tilbake på lageret
-- ============================================================================
create or replace function public.pipe_delete_order(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line record;
  v_balance numeric;
  v_number bigint;
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;

  select order_number into v_number from public.pipe_orders where id = p_order_id;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  for v_line in
    select pipe_type_id, name, quantity from public.pipe_order_lines where order_id = p_order_id
  loop
    if v_line.pipe_type_id is not null then
      update public.pipe_types set stock = stock + v_line.quantity
        where id = v_line.pipe_type_id
        returning stock into v_balance;

      insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note, created_by)
      values (v_line.pipe_type_id, v_line.name, v_line.quantity, v_balance, 'sletting',
              'Slettet bestilling #' || v_number, auth.uid());
    end if;
  end loop;

  delete from public.pipe_orders where id = p_order_id;
end;
$$;

revoke all on function public.pipe_delete_order(uuid) from public, anon;
grant execute on function public.pipe_delete_order(uuid) to authenticated;

-- ============================================================================
--  Fakturagrunnlag
-- ============================================================================
create or replace function public.pipe_create_invoice(
  p_customer_name text,
  p_period_from date,
  p_period_to date,
  p_order_ids uuid[],
  p_total numeric,
  p_note text default null
)
returns public.pipe_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invoice public.pipe_invoices;
  v_already int;
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;
  if p_order_ids is null or array_length(p_order_ids, 1) is null then
    raise exception 'Ingen bestillinger valgt';
  end if;

  -- Ei bestilling skal aldri hamne på to grunnlag. Sjekken ligg her og ikkje
  -- berre i grensesnittet, i tilfelle to faner blir brukte samtidig.
  select count(*) into v_already
  from public.pipe_orders
  where id = any(p_order_ids) and invoice_id is not null;

  if v_already > 0 then
    raise exception '% av bestillingene er allerede fakturert', v_already;
  end if;

  insert into public.pipe_invoices (customer_name, period_from, period_to, total, note)
  values (p_customer_name, p_period_from, p_period_to, coalesce(p_total, 0), p_note)
  returning * into v_invoice;

  update public.pipe_orders
  set invoice_id = v_invoice.id,
      status = case when status = 'ny' then 'behandlet' else status end
  where id = any(p_order_ids);

  return v_invoice;
end;
$$;

revoke all on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) from public, anon;
grant execute on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) to authenticated;

-- Angre eit grunnlag: bestillingane blir ufakturerte igjen, men statusen står.
create or replace function public.pipe_delete_invoice(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;
  update public.pipe_orders set invoice_id = null where invoice_id = p_id;
  delete from public.pipe_invoices where id = p_id;
end;
$$;

revoke all on function public.pipe_delete_invoice(uuid) from public, anon;
grant execute on function public.pipe_delete_invoice(uuid) to authenticated;

grant usage, select on sequence public.pipe_invoices_invoice_number_seq to authenticated;
grant usage, select on sequence public.pipe_orders_order_number_seq to anon, authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260810100100_rorlager_admins.sql
-- ══════════════════════════════════════════════════════════════════════

-- Superadmin og brukarregister.
--
-- Same mønster som leveringsseddel-appen: lista over kven som får administrere
-- brukarar ligg i databasen, ikkje i koden, slik at tilgang kan endrast utan ny
-- utrulling. Skriven idempotent så han kan køyrast i eit prosjekt der desse
-- tabellane allereie finst frå ein annan app.

create table if not exists public.super_admins (
  email text primary key,
  created_at timestamptz not null default now()
);

alter table public.super_admins enable row level security;

insert into public.super_admins (email) values ('thomashauge03@gmail.com')
on conflict (email) do nothing;

-- Sjekkar innlogga e-post mot lista. SECURITY DEFINER, så vanlege brukarar
-- aldri får lese sjølve lista over superadminar.
create or replace function public.is_super_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.super_admins
    where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

revoke all on function public.is_super_admin() from public, anon;
grant execute on function public.is_super_admin() to authenticated;

drop policy if exists "Super admin can read super_admins" on public.super_admins;
create policy "Super admin can read super_admins"
  on public.super_admins for select to authenticated
  using (public.is_super_admin());

-- Register over brukarane som er lagt inn i systemet. Sjølve pålogginga ligg i
-- auth.users; denne tabellen held namn, rolle og notat som admin kan sjå.
create table if not exists public.system_users (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  email text not null unique,
  full_name text,
  role text not null default 'admin',
  note text,
  created_by uuid default auth.uid()
);

alter table public.system_users enable row level security;

drop policy if exists "Super admin can read system_users" on public.system_users;
create policy "Super admin can read system_users"
  on public.system_users for select to authenticated
  using (public.is_super_admin());

drop policy if exists "Super admin can insert system_users" on public.system_users;
create policy "Super admin can insert system_users"
  on public.system_users for insert to authenticated
  with check (public.is_super_admin());

drop policy if exists "Super admin can update system_users" on public.system_users;
create policy "Super admin can update system_users"
  on public.system_users for update to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());

drop policy if exists "Super admin can delete system_users" on public.system_users;
create policy "Super admin can delete system_users"
  on public.system_users for delete to authenticated
  using (public.is_super_admin());

-- ══════════════════════════════════════════════════════════════════════
-- 20260810110000_invoice_keeps_status.sql
-- ══════════════════════════════════════════════════════════════════════

-- Fakturagrunnlaget skal ikkje flytte statusen på bestillingane.
--
-- Den første utgåva sette status = 'behandlet' på alle uttak med status 'ny' når
-- eit grunnlag blei laga. Det var feil av to grunnar: å fakturere og å ekspedere
-- er to ulike ting, og angre-knappen kunne ikkje setje statusen tilbake – han
-- veit ikkje kva han var før. Resultatet var ei stille endring som ikkje lét seg
-- reversere.
--
-- No rører grunnlaget berre invoice_id, som er nettopp det angre-knappen kan
-- nullstille. Status blir styrt der han høyrer heime: i bestillingslista.

create or replace function public.pipe_create_invoice(
  p_customer_name text,
  p_period_from date,
  p_period_to date,
  p_order_ids uuid[],
  p_total numeric,
  p_note text default null
)
returns public.pipe_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invoice public.pipe_invoices;
  v_already int;
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;
  if p_order_ids is null or array_length(p_order_ids, 1) is null then
    raise exception 'Ingen bestillinger valgt';
  end if;
  if p_period_from is null or p_period_to is null then
    raise exception 'Både fra- og til-dato må fylles ut';
  end if;

  -- Ei bestilling skal aldri hamne på to grunnlag. Sjekken ligg her og ikkje
  -- berre i grensesnittet, i tilfelle to faner blir brukte samtidig.
  select count(*) into v_already
  from public.pipe_orders
  where id = any(p_order_ids) and invoice_id is not null;

  if v_already > 0 then
    raise exception '% av bestillingene er allerede fakturert', v_already;
  end if;

  insert into public.pipe_invoices (customer_name, period_from, period_to, total, note)
  values (p_customer_name, p_period_from, p_period_to, coalesce(p_total, 0), p_note)
  returning * into v_invoice;

  update public.pipe_orders
  set invoice_id = v_invoice.id
  where id = any(p_order_ids);

  return v_invoice;
end;
$$;

revoke all on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) from public, anon;
grant execute on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260810120000_avanse.sql
-- ══════════════════════════════════════════════════════════════════════

-- Avanse: påslaget frå innkjøpspris til salspris.
--
-- Prislista frå grossisten er netto innkjøpspris. Salsprisen er den same
-- rekneoperasjonen på kvar einaste vare, og skal difor styrast eitt sted i
-- staden for å tastast inn 156 gonger.
--
-- Prisen blir REKNA UT OG LAGRA, ikkje utleidd ved lesing. Det er med vilje:
-- pipe_submit_order slår opp prisen i pipe_types når ei bestilling kjem inn, og
-- ei ordrelinje skal for alltid vise prisen som gjaldt den dagen. Blei prisen
-- rekna ut på nytt ved kvar visning, ville gamle bestillingar endra seg kvar
-- gong påslaget blei justert.

alter table public.pipe_settings
  add column if not exists markup_percent numeric not null default 25;

comment on column public.pipe_settings.markup_percent is
  'Standard påslag i prosent frå cost_price til price. Brukt av pipe_apply_markup.';

-- ============================================================================
--  Rekn ut prisane på nytt
--
--  p_percent      påslag i prosent (25 = 25 % på innkjøpsprisen)
--  p_category_id  avgrens til éi varegruppe, null = alle
--  p_pipe_type_ids avgrens til utvalde varer, null = alle
--  p_round_to     rund av til nærmaste (1 = heile kroner, 0.01 = øre)
--
--  Returnerer talet på varer som fekk ny pris.
-- ============================================================================
create or replace function public.pipe_apply_markup(
  p_percent numeric,
  p_category_id uuid default null,
  p_pipe_type_ids uuid[] default null,
  p_round_to numeric default 1
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
  v_round numeric;
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;
  if p_percent is null or p_percent < 0 then
    raise exception 'Påslaget må være null eller høyere';
  end if;
  if p_percent > 1000 then
    raise exception 'Påslaget er urimelig høyt';
  end if;

  -- Avrunding til 0 ville gitt divisjon på null lenger nede
  v_round := coalesce(nullif(p_round_to, 0), 1);

  update public.pipe_types
  set price = round((cost_price * (1 + p_percent / 100)) / v_round) * v_round
  where cost_price is not null
    and (p_category_id is null or category_id = p_category_id)
    and (p_pipe_type_ids is null or id = any(p_pipe_type_ids));

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.pipe_apply_markup(numeric, uuid, uuid[], numeric) from public, anon;
grant execute on function public.pipe_apply_markup(numeric, uuid, uuid[], numeric) to authenticated;

-- Kor mange varer som manglar innkjøpspris, og difor ikkje blir med på
-- utrekninga. Grensesnittet må kunne seie frå om det i staden for å la dei
-- stå att med gammal pris utan forklaring.
create or replace function public.pipe_missing_cost_count()
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::integer from public.pipe_types where cost_price is null;
$$;

revoke all on function public.pipe_missing_cost_count() from public, anon;
grant execute on function public.pipe_missing_cost_count() to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260810120100_katalog_dahl.sql
-- ══════════════════════════════════════════════════════════════════════

-- Varekatalog frå prislista til Brødrene Dahl (tilbod 94587, revidert 10.08.26).
--
-- Prisane i lista er NETTO innkjøpspris eks. mva. Dei blir lagde inn som
-- cost_price, og salsprisen er rekna ut med påslaget under. Påslaget ligg òg i
-- pipe_settings, slik at det kan endrast eitt sted seinare – sjå prisjusteringa
-- i adminpanelet.
--
-- Demokatalogen frå oppstarten blir fjerna. Bestillingar som alt peikar på dei
-- gamle varene beheld namn og pris på linjene sine; det er berre peikaren som
-- forsvinn, og det er med vilje: historikken skal ikkje endre seg.

/*
 * SEEDINGA KØYRER BERRE FØRSTE GONG.
 *
 * supabase-setup.sql er alle migrasjonane sette saman, og README-en fortel
 * operatøren at han skal køyre fila på nytt for å ta inn ei ny migrasjon. Utan
 * vakta under gjorde ei slik omkøyring dette, utan éi einaste feilmelding:
 *
 *   - sletta heile katalogen og gav alle varer nye id-ar
 *   - nulla lagerbehaldninga
 *   - sette påslaget tilbake til 25 %, same kva kontoret hadde justert det til
 *   - fjerna kvar vare kontoret sjølv hadde lagt inn
 *   - kasta innkjøpsprisane frå siste prisimport
 *   - nulla pipe_type_id på bestillingslinjer og lagerlogg, fordi kvar
 *     framandnøkkel hit er «on delete set null»
 *
 * Vakta spør om Dahl-katalogen alt ligg der. Gjer han det, er dette ei
 * omkøyring, og seedinga skal ikkje røre noko som helst.
 */

-- Startpåslag: 25 %
update public.pipe_settings
   set markup_percent = 25
 where id = 1
   and not exists (select 1 from public.pipe_types where sku = '3100501');

-- Demokatalogen frå oppstarten ut. Subspørjinga er ikkje korrelert, så han blir
-- rekna ut éin gong for heile setninga: anten forsvinn alt, eller ingenting.
delete from public.pipe_types
 where not exists (select 1 from public.pipe_types t where t.sku = '3100501');

-- Køyrer etter slettinga over, og ser difor ein tom katalog i førstegongstilfellet.
delete from public.pipe_categories
 where not exists (select 1 from public.pipe_types t where t.sku = '3100501');

insert into public.pipe_categories (name, color, sort_order) values
  ('Overvannsrør', '#2f6f9f', 1),
  ('Avløpsrør', '#5b6b7a', 2),
  ('Drensrør', '#6b8f3a', 3),
  ('PE trykkrør', '#1f2933', 4),
  ('Deler overvann', '#3f8fbf', 5),
  ('Deler avløp', '#8a7a5a', 6),
  ('PE-deler', '#4a4a4a', 7),
  ('Koblinger og kraner', '#a67c00', 8)
on conflict do nothing;

-- Overvannsrør (18 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '100 mm', '3100501', 'overvannsror-x-stream-sn8-100-mm', 'm', 66.7, 83.38, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '150 mm', '3100502', 'overvannsror-x-stream-sn8-150-mm', 'm', 120.4, 150.5, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '200 mm', '3100504', 'overvannsror-x-stream-sn8-200-mm', 'm', 195.4, 244.25, 0, 0, 3),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '250 mm', '3100506', 'overvannsror-x-stream-sn8-250-mm', 'm', 297.3, 371.63, 0, 0, 4),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '300 mm', '3100508', 'overvannsror-x-stream-sn8-300-mm', 'm', 405.7, 507.13, 0, 0, 5),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '400 mm', '3100511', 'overvannsror-x-stream-sn8-400-mm', 'm', 707.8, 884.75, 0, 0, 6),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '500 mm', '3100513', 'overvannsror-x-stream-sn8-500-mm', 'm', 1307.5, 1634.38, 0, 0, 7),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør X-Stream SN8', '600 mm', '3100515', 'overvannsror-x-stream-sn8-600-mm', 'm', 1418.8, 1773.5, 0, 0, 8),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør IQ SN8', '200/225 mm', '3012422', 'overvannsror-iq-sn8-200-225-mm', 'm', 214.3, 267.88, 0, 0, 9),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør IQ SN8', '300/338 mm', '3012426', 'overvannsror-iq-sn8-300-338-mm', 'm', 396.1, 495.13, 0, 0, 10),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør IQ SN8', '400/450 mm', '3012428', 'overvannsror-iq-sn8-400-450-mm', 'm', 644, 805, 0, 0, 11),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør IQ SN8', '500/560 mm', '3012431', 'overvannsror-iq-sn8-500-560-mm', 'm', 1138.1, 1422.63, 0, 0, 12),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør IQ SN8', '600/684 mm', '3012433', 'overvannsror-iq-sn8-600-684-mm', 'm', 1380.8, 1726, 0, 0, 13),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør IQ SN8', '800/902 mm', '3012436', 'overvannsror-iq-sn8-800-902-mm', 'm', 2736.3, 3420.38, 0, 0, 14),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør IQ SN8', '1000/1154 mm', '3012439', 'overvannsror-iq-sn8-1000-1154-mm', 'm', 6528, 8160, 0, 0, 15),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør PVC glatt', '110 mm', '2295601', 'overvannsror-pvc-glatt-110-mm', 'm', 63.7, 79.63, 0, 0, 16),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør PVC glatt', '160 mm', '2295603', 'overvannsror-pvc-glatt-160-mm', 'm', 148.2, 185.25, 0, 0, 17),
  ((select id from public.pipe_categories where name = 'Overvannsrør'), 'Overvannsrør PVC glatt', '200 mm', '2295604', 'overvannsror-pvc-glatt-200-mm', 'm', 190.8, 238.5, 0, 0, 18)
on conflict do nothing;

-- Avløpsrør (3 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'Avløpsrør'), 'Avløpsrør PVC', '110 mm', '2251059', 'avlopsror-pvc-110-mm', 'm', 63.7, 79.63, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'Avløpsrør'), 'Avløpsrør PVC', '160 mm', '2251119', 'avlopsror-pvc-160-mm', 'm', 148.5, 185.63, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'Avløpsrør'), 'Avløpsrør PVC', '200 mm', '2251159', 'avlopsror-pvc-200-mm', 'm', 190.1, 237.63, 0, 0, 3)
on conflict do nothing;

-- Drensrør (4 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'Drensrør'), 'Drensrør PE korrugert', '110 mm', '1381970', 'drensror-pe-korrugert-110-mm', 'm', 49.1, 61.38, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'Drensrør'), 'Drensrør PE korrugert', '160 mm', '1381971', 'drensror-pe-korrugert-160-mm', 'm', 124.5, 155.63, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'Drensrør'), 'Drensrør uten slisser', '83/100 mm', '3104919', 'drensror-uten-slisser-83-100-mm', 'm', 25.5, 31.88, 0, 0, 3),
  ((select id from public.pipe_categories where name = 'Drensrør'), 'Drensrør korrugert PEH', '83/100 mm', '3104629', 'drensror-korrugert-peh-83-100-mm', 'm', 21.76, 27.2, 0, 0, 4)
on conflict do nothing;

-- PE trykkrør (12 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 300 m)', '20 mm', '2392757', 'pe100-sdr11-trykkror-kveil-300-m-20-mm', 'm', 13.1, 16.38, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 50 m)', '20 mm', '2392743', 'pe100-sdr11-trykkror-kveil-50-m-20-mm', 'm', 14.6, 18.25, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 300 m)', '25 mm', '2392758', 'pe100-sdr11-trykkror-kveil-300-m-25-mm', 'm', 14.2, 17.75, 0, 0, 3),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 50 m)', '25 mm', '2392746', 'pe100-sdr11-trykkror-kveil-50-m-25-mm', 'm', 16, 20, 0, 0, 4),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 300 m)', '32 mm', '2392759', 'pe100-sdr11-trykkror-kveil-300-m-32-mm', 'm', 19.4, 24.25, 0, 0, 5),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 50 m)', '32 mm', '2392749', 'pe100-sdr11-trykkror-kveil-50-m-32-mm', 'm', 23, 28.75, 0, 0, 6),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 150 m)', '40 mm', '2392761', 'pe100-sdr11-trykkror-kveil-150-m-40-mm', 'm', 36.5, 45.63, 0, 0, 7),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 50 m)', '40 mm', '2392752', 'pe100-sdr11-trykkror-kveil-50-m-40-mm', 'm', 36.3, 45.38, 0, 0, 8),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 150 m)', '50 mm', '2392762', 'pe100-sdr11-trykkror-kveil-150-m-50-mm', 'm', 54.9, 68.63, 0, 0, 9),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 50 m)', '50 mm', '2392753', 'pe100-sdr11-trykkror-kveil-50-m-50-mm', 'm', 57.4, 71.75, 0, 0, 10),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 150 m)', '63 mm', '2392764', 'pe100-sdr11-trykkror-kveil-150-m-63-mm', 'm', 80.6, 100.75, 0, 0, 11),
  ((select id from public.pipe_categories where name = 'PE trykkrør'), 'PE100 SDR11 trykkrør (kveil 50 m)', '63 mm', '2392763', 'pe100-sdr11-trykkror-kveil-50-m-63-mm', 'm', 122.5, 153.13, 0, 0, 12)
on conflict do nothing;

-- Deler overvann (20 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 15°', '150 mm', '3100544', 'bend-x-stream-15gr-150-mm', 'stk', 202.6, 253.25, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 30°', '150 mm', '3100545', 'bend-x-stream-30gr-150-mm', 'stk', 202.6, 253.25, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 45°', '150 mm', '3100546', 'bend-x-stream-45gr-150-mm', 'stk', 202.6, 253.25, 0, 0, 3),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 90°', '150 mm', '3100547', 'bend-x-stream-90gr-150-mm', 'stk', 327, 408.75, 0, 0, 4),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Dobbeltmuffe X-Stream', '150 mm', '3100652', 'dobbeltmuffe-x-stream-150-mm', 'stk', 153.7, 192.13, 0, 0, 5),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 15°', '200 mm', '3100548', 'bend-x-stream-15gr-200-mm', 'stk', 370, 462.5, 0, 0, 6),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 30°', '200 mm', '3100549', 'bend-x-stream-30gr-200-mm', 'stk', 368.8, 461, 0, 0, 7),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 45°', '200 mm', '3100551', 'bend-x-stream-45gr-200-mm', 'stk', 368.8, 461, 0, 0, 8),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 90°', '200 mm', '3100552', 'bend-x-stream-90gr-200-mm', 'stk', 570, 712.5, 0, 0, 9),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Dobbeltmuffe X-Stream', '200 mm', '3100653', 'dobbeltmuffe-x-stream-200-mm', 'stk', 216.3, 270.38, 0, 0, 10),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 15°', '250 mm', '3100553', 'bend-x-stream-15gr-250-mm', 'stk', 1202.4, 1503, 0, 0, 11),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 30°', '250 mm', '3100554', 'bend-x-stream-30gr-250-mm', 'stk', 1202.4, 1503, 0, 0, 12),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 45°', '250 mm', '3100555', 'bend-x-stream-45gr-250-mm', 'stk', 1205.1, 1506.38, 0, 0, 13),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 90°', '250 mm', '3100556', 'bend-x-stream-90gr-250-mm', 'stk', 1701, 2126.25, 0, 0, 14),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Dobbeltmuffe X-Stream', '250 mm', '3100654', 'dobbeltmuffe-x-stream-250-mm', 'stk', 454.5, 568.13, 0, 0, 15),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 15°', '300 mm', '3100557', 'bend-x-stream-15gr-300-mm', 'stk', 1863.5, 2329.38, 0, 0, 16),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 30°', '300 mm', '3100558', 'bend-x-stream-30gr-300-mm', 'stk', 1863.5, 2329.38, 0, 0, 17),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 45°', '300 mm', '3100559', 'bend-x-stream-45gr-300-mm', 'stk', 1865, 2331.25, 0, 0, 18),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Bend X-Stream 90°', '300 mm', '3100561', 'bend-x-stream-90gr-300-mm', 'stk', 2613, 3266.25, 0, 0, 19),
  ((select id from public.pipe_categories where name = 'Deler overvann'), 'Dobbeltmuffe X-Stream', '300 mm', '3100655', 'dobbeltmuffe-x-stream-300-mm', 'stk', 510.4, 638, 0, 0, 20)
on conflict do nothing;

-- Deler avløp (36 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 15°', '110 mm', '2252254', 'bend-grunnavlop-15gr-110-mm', 'stk', 28.1, 35.13, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 30°', '110 mm', '2252264', 'bend-grunnavlop-30gr-110-mm', 'stk', 28.1, 35.13, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 45°', '110 mm', '2252269', 'bend-grunnavlop-45gr-110-mm', 'stk', 28.1, 35.13, 0, 0, 3),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 90°', '110 mm', '2252279', 'bend-grunnavlop-90gr-110-mm', 'stk', 39, 48.75, 0, 0, 4),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 15°', '160 mm', '2252374', 'bend-grunnavlop-15gr-160-mm', 'stk', 108.4, 135.5, 0, 0, 5),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 30°', '160 mm', '2252384', 'bend-grunnavlop-30gr-160-mm', 'stk', 121.9, 152.38, 0, 0, 6),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 45°', '160 mm', '2252389', 'bend-grunnavlop-45gr-160-mm', 'stk', 121.9, 152.38, 0, 0, 7),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 90°', '160 mm', '2252394', 'bend-grunnavlop-90gr-160-mm', 'stk', 205.5, 256.88, 0, 0, 8),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 15°', '200 mm', '2252409', 'bend-grunnavlop-15gr-200-mm', 'stk', 251.7, 314.63, 0, 0, 9),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 30°', '200 mm', '2252419', 'bend-grunnavlop-30gr-200-mm', 'stk', 260.3, 325.38, 0, 0, 10),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 45°', '200 mm', '2252424', 'bend-grunnavlop-45gr-200-mm', 'stk', 260.5, 325.63, 0, 0, 11),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend grunnavløp 90°', '200 mm', '2252434', 'bend-grunnavlop-90gr-200-mm', 'stk', 472.5, 590.63, 0, 0, 12),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Grenrør grunnavløp', '110 mm', '2253014', 'grenror-grunnavlop-110-mm', 'stk', 65.4, 81.75, 0, 0, 13),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Grenrør grunnavløp', '160X110 mm', '2253044', 'grenror-grunnavlop-160x110-mm', 'stk', 118.4, 148, 0, 0, 14),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Grenrør grunnavløp', '160 mm', '2253054', 'grenror-grunnavlop-160-mm', 'stk', 175.4, 219.25, 0, 0, 15),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Grenrør grunnavløp 45°', '200X110 mm', '2253084', 'grenror-grunnavlop-45gr-200x110-mm', 'stk', 327.7, 409.63, 0, 0, 16),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Grenrør grunnavløp', '200X160 mm', '2253094', 'grenror-grunnavlop-200x160-mm', 'stk', 309.9, 387.38, 0, 0, 17),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Løpemuffe grunnavløp', '110 mm', '2255209', 'lopemuffe-grunnavlop-110-mm', 'stk', 36.1, 45.13, 0, 0, 18),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Løpemuffe grunnavløp', '160 mm', '2255224', 'lopemuffe-grunnavlop-160-mm', 'stk', 85.9, 107.38, 0, 0, 19),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Løpemuffe grunnavløp', '200 mm', '2255234', 'lopemuffe-grunnavlop-200-mm', 'stk', 172.2, 215.25, 0, 0, 20),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Dobbelmuffe grunnavløp', '110 mm', '2255009', 'dobbelmuffe-grunnavlop-110-mm', 'stk', 36.3, 45.38, 0, 0, 21),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Dobbelmuffe grunnavløp', '160 mm', '2255024', 'dobbelmuffe-grunnavlop-160-mm', 'stk', 85.9, 107.38, 0, 0, 22),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Dobbelmuffe grunnavløp', '200 mm', '2255034', 'dobbelmuffe-grunnavlop-200-mm', 'stk', 172.2, 215.25, 0, 0, 23),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Ters grunnavløp', '110 mm', '2254709', 'ters-grunnavlop-110-mm', 'stk', 37.6, 47, 0, 0, 24),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Ters grunnavløp', '160 mm', '2254724', 'ters-grunnavlop-160-mm', 'stk', 62.9, 78.63, 0, 0, 25),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Ters grunnavløp', '200 mm', '2254734', 'ters-grunnavlop-200-mm', 'stk', 101.8, 127.25, 0, 0, 26),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 11°', '160 mm', '2251669', 'bend-langt-avlop-11gr-160-mm', 'stk', 691, 863.75, 0, 0, 27),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 22°', '160 mm', '2251679', 'bend-langt-avlop-22gr-160-mm', 'stk', 691, 863.75, 0, 0, 28),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 30°', '160 mm', '2251684', 'bend-langt-avlop-30gr-160-mm', 'stk', 691, 863.75, 0, 0, 29),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 45°', '160 mm', '2251689', 'bend-langt-avlop-45gr-160-mm', 'stk', 691, 863.75, 0, 0, 30),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 11°', '200 mm', '2251749', 'bend-langt-avlop-11gr-200-mm', 'stk', 1224.8, 1531, 0, 0, 31),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 22°', '200 mm', '2251759', 'bend-langt-avlop-22gr-200-mm', 'stk', 1224.8, 1531, 0, 0, 32),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 30°', '200 mm', '2251764', 'bend-langt-avlop-30gr-200-mm', 'stk', 1224.8, 1531, 0, 0, 33),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Bend langt avløp 45°', '200 mm', '2251769', 'bend-langt-avlop-45gr-200-mm', 'stk', 1224.8, 1531, 0, 0, 34),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Stake- og spylegren PP', '110/200 mm', '3210046', 'stake-og-spylegren-pp-110-200-mm', 'stk', 546.5, 683.13, 0, 0, 35),
  ((select id from public.pipe_categories where name = 'Deler avløp'), 'Stake- og spylegren PP', '160/200 mm', '3210047', 'stake-og-spylegren-pp-160-200-mm', 'stk', 746.8, 933.5, 0, 0, 36)
on conflict do nothing;

-- PE-deler (44 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '32 mm', '2265541', 'elektromuffe-pe100-32-mm', 'stk', 46.58, 58.22, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '40 mm', '2265542', 'elektromuffe-pe100-40-mm', 'stk', 46.58, 58.22, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '50 mm', '2265543', 'elektromuffe-pe100-50-mm', 'stk', 67.66, 84.57, 0, 0, 3),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '63 mm', '2265544', 'elektromuffe-pe100-63-mm', 'stk', 70.38, 87.98, 0, 0, 4),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '75 mm', '2265545', 'elektromuffe-pe100-75-mm', 'stk', 100.64, 125.8, 0, 0, 5),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '90 mm', '2265546', 'elektromuffe-pe100-90-mm', 'stk', 140.42, 175.52, 0, 0, 6),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '110 mm', '2265547', 'elektromuffe-pe100-110-mm', 'stk', 166.94, 208.68, 0, 0, 7),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '125 mm', '2265548', 'elektromuffe-pe100-125-mm', 'stk', 253.3, 316.63, 0, 0, 8),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '140 mm', '2265549', 'elektromuffe-pe100-140-mm', 'stk', 270.3, 337.88, 0, 0, 9),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '160 mm', '2265551', 'elektromuffe-pe100-160-mm', 'stk', 302.6, 378.25, 0, 0, 10),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '180 mm', '2265552', 'elektromuffe-pe100-180-mm', 'stk', 487.9, 609.88, 0, 0, 11),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '250 mm', '2265555', 'elektromuffe-pe100-250-mm', 'stk', 1040.4, 1300.5, 0, 0, 12),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '280 mm', '2265556', 'elektromuffe-pe100-280-mm', 'stk', 1264.8, 1581, 0, 0, 13),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '315 mm', '2265557', 'elektromuffe-pe100-315-mm', 'stk', 1509.6, 1887, 0, 0, 14),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '200 mm', '2265553', 'elektromuffe-pe100-200-mm', 'stk', 537.2, 671.5, 0, 0, 15),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektromuffe PE100', '225 mm', '2265554', 'elektromuffe-pe100-225-mm', 'stk', 601.8, 752.25, 0, 0, 16),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '32 mm', '2265571', 'elektroalbue-pe100-90gr-32-mm', 'stk', 88.74, 110.93, 0, 0, 17),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '40 mm', '2265572', 'elektroalbue-pe100-90gr-40-mm', 'stk', 108.8, 136, 0, 0, 18),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '50 mm', '2265573', 'elektroalbue-pe100-90gr-50-mm', 'stk', 140.76, 175.95, 0, 0, 19),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '63 mm', '2265574', 'elektroalbue-pe100-90gr-63-mm', 'stk', 158.44, 198.05, 0, 0, 20),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '75 mm', '2265575', 'elektroalbue-pe100-90gr-75-mm', 'stk', 251.6, 314.5, 0, 0, 21),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '90 mm', '2265576', 'elektroalbue-pe100-90gr-90-mm', 'stk', 287.3, 359.13, 0, 0, 22),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '110 mm', '2265577', 'elektroalbue-pe100-90gr-110-mm', 'stk', 404.6, 505.75, 0, 0, 23),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '125 mm', '2265578', 'elektroalbue-pe100-90gr-125-mm', 'stk', 579.7, 724.63, 0, 0, 24),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 90°', '160 mm', '2265579', 'elektroalbue-pe100-90gr-160-mm', 'stk', 965.6, 1207, 0, 0, 25),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '32 mm', '2265581', 'elektroalbue-pe100-45gr-32-mm', 'stk', 89.76, 112.2, 0, 0, 26),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '40 mm', '2265582', 'elektroalbue-pe100-45gr-40-mm', 'stk', 107.78, 134.73, 0, 0, 27),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '50 mm', '2265583', 'elektroalbue-pe100-45gr-50-mm', 'stk', 141.78, 177.23, 0, 0, 28),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '63 mm', '2265584', 'elektroalbue-pe100-45gr-63-mm', 'stk', 158.78, 198.48, 0, 0, 29),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '75 mm', '2265585', 'elektroalbue-pe100-45gr-75-mm', 'stk', 273.7, 342.13, 0, 0, 30),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '90 mm', '2265586', 'elektroalbue-pe100-45gr-90-mm', 'stk', 287.3, 359.13, 0, 0, 31),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '110 mm', '2265587', 'elektroalbue-pe100-45gr-110-mm', 'stk', 406.3, 507.88, 0, 0, 32),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '125 mm', '2265588', 'elektroalbue-pe100-45gr-125-mm', 'stk', 578, 722.5, 0, 0, 33),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Elektroalbue PE100 45°', '160 mm', '2265589', 'elektroalbue-pe100-45gr-160-mm', 'stk', 965.6, 1207, 0, 0, 34),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'T-rør elektro PE100 90°', '32 mm', '2462163', 't-ror-elektro-pe100-90gr-32-mm', 'stk', 117.64, 147.05, 0, 0, 35),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'T-rør elektro PE100 90°', '40 mm', '2462165', 't-ror-elektro-pe100-90gr-40-mm', 'stk', 135.66, 169.58, 0, 0, 36),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'T-rør elektro PE100 90°', '50 mm', '2462167', 't-ror-elektro-pe100-90gr-50-mm', 'stk', 173.4, 216.75, 0, 0, 37),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'T-rør elektro PE100 90°', '63 mm', '2462169', 't-ror-elektro-pe100-90gr-63-mm', 'stk', 197.2, 246.5, 0, 0, 38),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Reduksjon elektro PE100', '40-32 mm', '2462209', 'reduksjon-elektro-pe100-40-32-mm', 'stk', 99.28, 124.1, 0, 0, 39),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Reduksjon elektro PE100', '50-32 mm', '2462213', 'reduksjon-elektro-pe100-50-32-mm', 'stk', 124.44, 155.55, 0, 0, 40),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Reduksjon elektro PE100', '50-40 mm', '2462216', 'reduksjon-elektro-pe100-50-40-mm', 'stk', 137.36, 171.7, 0, 0, 41),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Reduksjon elektro PE100', '63-32 mm', '2462219', 'reduksjon-elektro-pe100-63-32-mm', 'stk', 148.24, 185.3, 0, 0, 42),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Reduksjon elektro PE100', '63-40 mm', '2462223', 'reduksjon-elektro-pe100-63-40-mm', 'stk', 148.24, 185.3, 0, 0, 43),
  ((select id from public.pipe_categories where name = 'PE-deler'), 'Reduksjon elektro PE100', '63-50 mm', '2462226', 'reduksjon-elektro-pe100-63-50-mm', 'stk', 148.24, 185.3, 0, 0, 44)
on conflict do nothing;

-- Koblinger og kraner (19 varer)
insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
values
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Union Isiflo', '32 mm', '2561034', 'union-isiflo-32-mm', 'stk', 261.4, 326.75, 0, 0, 1),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Union Isiflo', '40 mm', '2561039', 'union-isiflo-40-mm', 'stk', 426.2, 532.75, 0, 0, 2),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Union Isiflo', '50 mm', '2561044', 'union-isiflo-50-mm', 'stk', 659, 823.75, 0, 0, 3),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Union Isiflo', '25 mm', '2561029', 'union-isiflo-25-mm', 'stk', 203.7, 254.63, 0, 0, 4),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Union Isiflo', '63 mm', '2561162', 'union-isiflo-63-mm', 'stk', 1011.8, 1264.75, 0, 0, 5),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Tippunion Isiflo × 3/4"', '25 mm', '2561429', 'tippunion-isiflo-3-4-25-mm', 'stk', 153.8, 192.25, 0, 0, 6),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Tippunion Isiflo × 1"', '32 mm', '2561434', 'tippunion-isiflo-1-32-mm', 'stk', 170.1, 212.63, 0, 0, 7),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Tippunion Isiflo × 1.1/4"', '40 mm', '2561439', 'tippunion-isiflo-1-1-4-40-mm', 'stk', 306.7, 383.38, 0, 0, 8),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Tippunion Isiflo × 1.1/2"', '50 mm', '2561444', 'tippunion-isiflo-1-1-2-50-mm', 'stk', 486.8, 608.5, 0, 0, 9),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Tippunion Isiflo × 2"', '63 mm', '2561164', 'tippunion-isiflo-2-63-mm', 'stk', 773, 966.25, 0, 0, 10),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Støttehylse Isiflo', '25 mm', '2564029', 'stottehylse-isiflo-25-mm', 'stk', 37.1, 46.38, 0, 0, 11),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Støttehylse Isiflo', '32 mm', '2564034', 'stottehylse-isiflo-32-mm', 'stk', 42.2, 52.75, 0, 0, 12),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Støttehylse Isiflo', '40 mm', '2564039', 'stottehylse-isiflo-40-mm', 'stk', 82.6, 103.25, 0, 0, 13),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Støttehylse Isiflo', '50 mm', '2564044', 'stottehylse-isiflo-50-mm', 'stk', 105, 131.25, 0, 0, 14),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Støttehylse Isiflo', '63 mm', '2564054', 'stottehylse-isiflo-63-mm', 'stk', 147.35, 184.19, 0, 0, 15),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Bakkekran Isiflo m/mutter', '32 mm', '3383606', 'bakkekran-isiflo-m-mutter-32-mm', 'stk', 990.1, 1237.63, 0, 0, 16),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Bakkekran Isiflo m/mutter', '40 mm', '3383608', 'bakkekran-isiflo-m-mutter-40-mm', 'stk', 1899.6, 2374.5, 0, 0, 17),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Spindelforlenger XO 97-165 cm', null, '3351033', 'spindelforlenger-xo-97-165-cm', 'stk', 539, 673.75, 0, 0, 18),
  ((select id from public.pipe_categories where name = 'Koblinger og kraner'), 'Spindelforlenger XO 147-266 cm', null, '3351032', 'spindelforlenger-xo-147-266-cm', 'stk', 621.25, 776.56, 0, 0, 19)
on conflict do nothing;

-- ══════════════════════════════════════════════════════════════════════
-- 20260810130000_prisimport.sql
-- ══════════════════════════════════════════════════════════════════════

-- Import av prisliste frå grossist.
--
-- Nøkkelen er varenummeret (sku). Namn, dimensjon, hylleplass og beholdning blir
-- IKKJE rørte: admin kan ha retta dei for hand, og ei prisoppdatering skal ikkje
-- skrive over det arbeidet. Det einaste som blir endra er innkjøpsprisen og
-- salsprisen som følgjer av han.
--
-- Alt skjer i éin operasjon. 156 enkeltoppdateringar frå nettlesaren ville teke
-- lang tid og kunne stoppa halvvegs, og då hadde halve katalogen hatt nye prisar
-- og halve gamle – utan at nokon visste kvar grensa gjekk.

create or replace function public.pipe_import_costs(
  p_rows jsonb,
  p_percent numeric,
  p_round_to numeric default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_round numeric;
  v_updated integer;
  v_unmatched text[];
begin
  if auth.uid() is null then
    raise exception 'Krever innlogging';
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Ingen varelinjer å importere';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'For mange varelinjer i én import';
  end if;
  if p_percent is null or p_percent < 0 or p_percent > 1000 then
    raise exception 'Ugyldig påslag';
  end if;

  v_round := coalesce(nullif(p_round_to, 0), 1);

  create temporary table if not exists _pipe_import (sku text primary key, cost numeric) on commit drop;
  delete from _pipe_import;

  insert into _pipe_import (sku, cost)
  select btrim(r ->> 'sku'), (r ->> 'cost')::numeric
  from jsonb_array_elements(p_rows) r
  where btrim(coalesce(r ->> 'sku', '')) <> ''
    and (r ->> 'cost')::numeric > 0
  on conflict (sku) do nothing;

  update public.pipe_types t
  set cost_price = i.cost,
      price = round((i.cost * (1 + p_percent / 100)) / v_round) * v_round
  from _pipe_import i
  where btrim(t.sku) = i.sku;

  get diagnostics v_updated = row_count;

  -- Varenummer i fila som ikkje finst i katalogen. Grensesnittet tilbyr å
  -- opprette dei, men det skal vere eit eige, medvite val.
  select coalesce(array_agg(i.sku), '{}')
  into v_unmatched
  from _pipe_import i
  where not exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku);

  return jsonb_build_object(
    'updated', v_updated,
    'received', (select count(*) from _pipe_import),
    'unmatched', to_jsonb(v_unmatched)
  );
end;
$$;

revoke all on function public.pipe_import_costs(jsonb, numeric, numeric) from public, anon;
grant execute on function public.pipe_import_costs(jsonb, numeric, numeric) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260812090000_tilgangsmodell.sql
-- ══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════
-- Tilgang krever nå en rad i system_users.
--
-- Før dette var HVER policy på HVER pipe_*-tabell
-- `to authenticated using (true) with check (true)`. Alle med en innlogging
-- hadde alt: lager, priser, ordrer, fakturaer og innstillinger. Og
-- selvregistrering er på i prosjektet, så den som kunne ta imot e-post kunne
-- registrere seg og få det.
--
-- Verre: de seks SECURITY DEFINER-funksjonene omgår RLS helt. De sjekket bare
-- `auth.uid() is null`, altså «er du logget inn», og en fremmed kunne dermed
-- justere lager, endre alle priser med påslag, opprette og slette fakturaer og
-- slette ordrer gjennom RPC – uansett hva policyene sa.
--
-- system_users fantes allerede, med (email, full_name, role, note), men den var
-- TOM og ble ikke lest av noen policy, funksjon eller trigger. Den var et
-- passivt register: adminbordet skrev rader dit i den tro at det ga tilgang, og
-- slettet rader i den tro at det fjernet tilgang. Ingen av delene skjedde.
--
-- Notatet i adminbordets register sa «Rollen ligger i admin_brukere». Den
-- tabellen finnes ikke i rørlageret i det hele tatt.
--
-- REKKEFØLGEN I DENNE FILA ER IKKE VILKÅRLIG. Brukeren legges inn FØR noe
-- strammes. Motsatt rekkefølge låser ut den som er innlogget nå, inkludert den
-- som skal rette det.
-- ═══════════════════════════════════════════════════════════


-- ── 1. Dagens bruker inn, før noe strammes ──
--
-- Målt i auth.users 2026-08-12: én bekreftet konto, sist innlogget 10. august.
-- Den står også i super_admins og ville sluppet inn uansett, men raden legges
-- inn likevel: den gjør tilgangen synlig i adminbordet, og super_admins er
-- retten til å bestemme hvem ANDRE som slipper inn – ikke det samme som å være
-- bruker.

insert into public.system_users (email, full_name, role, note)
values
  ('thomashauge03@gmail.com', 'Thomas Hauge', 'admin',
   'Lagt inn da rollemodellen ble slått på. Står også i super_admins.')
on conflict (email) do nothing;


-- ── 2. Funksjonen policyene spør ──
--
-- SECURITY DEFINER fordi den leser system_users, som bare en super admin har
-- leserett til. Uten definer ville hver policy kalt en funksjon som selv blir
-- stoppet av en policy – en rekursjon Postgres avviser.
--
-- Nøkkelen er E-POSTEN fra JWT-en, ikke auth.uid(). Det er en bevisst
-- videreføring av mønsteret i is_super_admin(): en rad kan legges inn FØR
-- personen har registrert seg, og virker fra første innlogging. Med auth-id som
-- nøkkel måtte kontoen finnes først.

create or replace function public.hm_har_tilgang()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.system_users
     where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  ) or public.is_super_admin();
$$;

comment on function public.hm_har_tilgang() is
  'Har den innloggede tilgang til admindelen? Rad i system_users, eller super admin. Brukes av hver policy og hver SECURITY DEFINER-funksjon.';

-- anon har ingenting å gjøre her: kundeflyten går på egne policyer og på
-- pipe_submit_order, som med vilje står uten vakt.
revoke all on function public.hm_har_tilgang() from public;
grant execute on function public.hm_har_tilgang() to authenticated;


/*
 * Rollen, til visning og til framtidig avgrensning per tabell.
 *
 * MERK: rollen avgrenser ingenting ennå. 'admin', 'kontor' og 'lager' har i dag
 * samme tilgang, og det er sant framfor å late som noe annet. Å skille dem
 * krever en beslutning om hva en lagerarbeider IKKE skal se, og den er ikke
 * tatt.
 */
create or replace function public.hm_rolle()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when public.is_super_admin() then 'super_admin'
    else (
      select role from public.system_users
       where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
       limit 1
    )
  end;
$$;

comment on function public.hm_rolle() is
  'Rollen til den innloggede: super_admin, eller role fra system_users. Null uten tilgang. Avgrenser ingenting ennå.';

revoke all on function public.hm_rolle() from public;
grant execute on function public.hm_rolle() to authenticated;


-- ── 2b. Den ene funksjonen som ikke er plpgsql ──
--
-- pipe_missing_cost_count er en sql-funksjon, så det går ikke å legge inn en
-- `raise` i den. Vakta blir en case i stedet: uten tilgang gir den null, ikke
-- et tall. Lekkasjen var liten – hvor mange rørtyper som mangler innkjøpspris –
-- men den var der, og den var gratis å lukke.

create or replace function public.pipe_missing_cost_count()
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select case
    when public.hm_har_tilgang()
      then (select count(*)::integer from public.pipe_types where cost_price is null)
    else null
  end;
$$;


-- ═══════════════════════════════════════════════════════════
-- 3. SECURITY DEFINER-funksjonene
--
-- Disse omgår RLS. Uten vakt her ville policyene under vært uten virkning:
-- en fremmed som registrerer seg kunne justere lager, endre alle priser,
-- opprette og slette fakturaer og slette ordrer gjennom RPC uten å røre en
-- tabell direkte.
--
-- Kroppene er hentet ordrett fra basen og bare fått vakta byttet eller lagt
-- inn. Ingen logikk er endret.
-- ═══════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.pipe_adjust_stock(p_pipe_type_id uuid, p_change numeric, p_reason text DEFAULT 'justering'::text, p_note text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_balance numeric;
  v_name text;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_change is null or p_change = 0 then
    raise exception 'Endringen må være forskjellig fra null';
  end if;

  update public.pipe_types
    set stock = stock + p_change
    where id = p_pipe_type_id
    returning stock, name into v_balance, v_name;

  if not found then
    raise exception 'Ukjent rørtype';
  end if;

  insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note, created_by)
  values (p_pipe_type_id, v_name, p_change, v_balance, coalesce(p_reason, 'justering'), p_note, auth.uid());

  return v_balance;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.pipe_apply_markup(p_percent numeric, p_category_id uuid DEFAULT NULL::uuid, p_pipe_type_ids uuid[] DEFAULT NULL::uuid[], p_round_to numeric DEFAULT 1)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_count integer;
  v_round numeric;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_percent is null or p_percent < 0 then
    raise exception 'Påslaget må være null eller høyere';
  end if;
  if p_percent > 1000 then
    raise exception 'Påslaget er urimelig høyt';
  end if;

  -- Avrunding til 0 ville gitt divisjon på null lenger nede
  v_round := coalesce(nullif(p_round_to, 0), 1);

  update public.pipe_types
  set price = round((cost_price * (1 + p_percent / 100)) / v_round) * v_round
  where cost_price is not null
    and (p_category_id is null or category_id = p_category_id)
    and (p_pipe_type_ids is null or id = any(p_pipe_type_ids));

  get diagnostics v_count = row_count;
  return v_count;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.pipe_create_invoice(p_customer_name text, p_period_from date, p_period_to date, p_order_ids uuid[], p_total numeric, p_note text DEFAULT NULL::text)
 RETURNS pipe_invoices
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_invoice public.pipe_invoices;
  v_already int;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_order_ids is null or array_length(p_order_ids, 1) is null then
    raise exception 'Ingen bestillinger valgt';
  end if;
  if p_period_from is null or p_period_to is null then
    raise exception 'Både fra- og til-dato må fylles ut';
  end if;

  -- Ei bestilling skal aldri hamne på to grunnlag. Sjekken ligg her og ikkje
  -- berre i grensesnittet, i tilfelle to faner blir brukte samtidig.
  select count(*) into v_already
  from public.pipe_orders
  where id = any(p_order_ids) and invoice_id is not null;

  if v_already > 0 then
    raise exception '% av bestillingene er allerede fakturert', v_already;
  end if;

  insert into public.pipe_invoices (customer_name, period_from, period_to, total, note)
  values (p_customer_name, p_period_from, p_period_to, coalesce(p_total, 0), p_note)
  returning * into v_invoice;

  update public.pipe_orders
  set invoice_id = v_invoice.id
  where id = any(p_order_ids);

  return v_invoice;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.pipe_delete_invoice(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  update public.pipe_orders set invoice_id = null where invoice_id = p_id;
  delete from public.pipe_invoices where id = p_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.pipe_delete_order(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_line record;
  v_balance numeric;
  v_number bigint;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  select order_number into v_number from public.pipe_orders where id = p_order_id;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  for v_line in
    select pipe_type_id, name, quantity from public.pipe_order_lines where order_id = p_order_id
  loop
    if v_line.pipe_type_id is not null then
      update public.pipe_types set stock = stock + v_line.quantity
        where id = v_line.pipe_type_id
        returning stock into v_balance;

      insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note, created_by)
      values (v_line.pipe_type_id, v_line.name, v_line.quantity, v_balance, 'sletting',
              'Slettet bestilling #' || v_number, auth.uid());
    end if;
  end loop;

  delete from public.pipe_orders where id = p_order_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.pipe_set_stock(p_pipe_type_id uuid, p_stock numeric, p_note text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_old numeric;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  select stock into v_old from public.pipe_types where id = p_pipe_type_id;
  if not found then
    raise exception 'Ukjent rørtype';
  end if;

  if v_old = p_stock then
    return v_old;
  end if;

  return public.pipe_adjust_stock(p_pipe_type_id, p_stock - v_old, 'opptelling', p_note);
end;
$function$
;

-- ═══════════════════════════════════════════════════════════
-- 4. Policyene
--
-- ALTER framfor DROP + CREATE: ingen glippe der tabellen står uten policy.
-- Bare klausulene som finnes endres – en INSERT-policy har bare with check.
-- Lista er generert fra pg_policies, ikke skrevet fra hukommelsen.
--
-- De offentlige policyene står URØRT. En anonym forespørsel kan bare bruke
-- {public}-policyer, så å stramme authenticated-policyene kan ikke røre
-- kundeflyten.
-- ═══════════════════════════════════════════════════════════

alter policy "pipe_categories admin" on public.pipe_categories
  using (public.hm_har_tilgang())
  with check (public.hm_har_tilgang());

alter policy "pipe_invoices admin" on public.pipe_invoices
  using (public.hm_har_tilgang())
  with check (public.hm_har_tilgang());

alter policy "pipe_order_lines admin" on public.pipe_order_lines
  using (public.hm_har_tilgang())
  with check (public.hm_har_tilgang());

alter policy "pipe_orders admin" on public.pipe_orders
  using (public.hm_har_tilgang())
  with check (public.hm_har_tilgang());

alter policy "pipe_settings admin" on public.pipe_settings
  using (public.hm_har_tilgang())
  with check (public.hm_har_tilgang());

alter policy "pipe_stock_log admin" on public.pipe_stock_log
  using (public.hm_har_tilgang())
  with check (public.hm_har_tilgang());

alter policy "pipe_types admin" on public.pipe_types
  using (public.hm_har_tilgang())
  with check (public.hm_har_tilgang());

-- ══════════════════════════════════════════════════════════════════════
-- 20260831000000_prisimport_bak_tilgangsvakt.sql
-- ══════════════════════════════════════════════════════════════════════

-- ---------------------------------------------------------------------------
-- pipe_import_costs: manglande tilgangsvakt
-- ---------------------------------------------------------------------------
--
-- 20260812090000_tilgangsmodell.sql stramma inn heile systemet: kvar RLS-policy
-- og kvar SECURITY DEFINER-funksjon fekk hm_har_tilgang() som vakt, fordi
-- sjølvregistrering er på og «authenticated» difor tyder «kven som helst på
-- internett». Migrasjonen tok dei seks funksjonane den visste om, pluss
-- pipe_missing_cost_count.
--
-- pipe_import_costs vart oppretta i 20260810130000_prisimport.sql og gjekk
-- under radaren. Ho står framleis med berre
--
--     if auth.uid() is null then raise exception 'Krever innlogging'; end if;
--
-- Funksjonen er SECURITY DEFINER og skriv cost_price og price på pipe_types,
-- altså går ho utanom RLS. Ein framand som registrerer seg får ein JWT, men
-- ingen rad i system_users — alt anna stoppar han. Denne eine gjorde det ikkje:
-- han kunne lese sku fritt frå den offentlege katalogen, kalle
--
--     rpc('pipe_import_costs', { p_rows: [{sku:'…', cost:0.01}], p_percent:0 })
--
-- og skrive om heile prislista. Kombinert med open ordreinnsending: sett prisen
-- til null, bestill billig.
--
-- Funksjonskroppen er uendra frå originalen. Einaste skilnaden er vakta.

create or replace function public.pipe_import_costs(
  p_rows jsonb,
  p_percent numeric,
  p_round_to numeric default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_round numeric;
  v_updated integer;
  v_unmatched text[];
begin
  -- Same vakt som dei andre skrivefunksjonane. auth.uid() aleine er ikkje nok:
  -- innlogga og autorisert er to ulike ting når kven som helst kan registrere seg.
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang';
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Ingen varelinjer å importere';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'For mange varelinjer i én import';
  end if;
  if p_percent is null or p_percent < 0 or p_percent > 1000 then
    raise exception 'Ugyldig påslag';
  end if;

  v_round := coalesce(nullif(p_round_to, 0), 1);

  create temporary table if not exists _pipe_import (sku text primary key, cost numeric) on commit drop;
  delete from _pipe_import;

  insert into _pipe_import (sku, cost)
  select btrim(r ->> 'sku'), (r ->> 'cost')::numeric
  from jsonb_array_elements(p_rows) r
  where btrim(coalesce(r ->> 'sku', '')) <> ''
    and (r ->> 'cost')::numeric > 0
  on conflict (sku) do nothing;

  update public.pipe_types t
  set cost_price = i.cost,
      price = round((i.cost * (1 + p_percent / 100)) / v_round) * v_round
  from _pipe_import i
  where btrim(t.sku) = i.sku;

  get diagnostics v_updated = row_count;

  -- Varenummer i fila som ikkje finst i katalogen. Grensesnittet tilbyr å
  -- opprette dei, men det skal vere eit eige, medvite val.
  select coalesce(array_agg(i.sku), '{}')
  into v_unmatched
  from _pipe_import i
  where not exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku);

  return jsonb_build_object(
    'updated', v_updated,
    'received', (select count(*) from _pipe_import),
    'unmatched', to_jsonb(v_unmatched)
  );
end;
$$;

revoke all on function public.pipe_import_costs(jsonb, numeric, numeric) from public, anon;
grant execute on function public.pipe_import_costs(jsonb, numeric, numeric) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260903090000_prosjekt_tilgang.sql
-- ══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════
-- Rollene begynner å bety noe.
--
-- Fram til nå har én rad i system_users gitt alt. hm_har_tilgang() er sann for
-- enhver rad, og hm_rolle() står med kommentaren «Avgrenser ingenting ennå».
-- Det holdt så lenge alle med innlogging satt på kontoret.
--
-- Nå skal folk på byggeplassen logge inn for å melde behov og kvittere for
-- mottak. Uten et skille ville de samtidig fått fakturagrunnlaget,
-- innkjøpsprisene, lagerstyringen og prisjusteringen.
--
--
-- HVORFOR hm_har_tilgang() BLIR STÅENDE SOM ET ALIAS
--
-- Vakta kalles femten steder: sju policyer og åtte SECURITY DEFINER-funksjoner.
-- Å bytte den hvert sted ville betydd å skrive åtte funksjonskropper om igjen,
-- og forrige tilgangsmigrasjon advarte mot nettopp dette: «Lista er generert fra
-- pg_policies, ikke skrevet fra hukommelsen.» En kropp tastet feil fra minnet er
-- en stille regresjon i en SECURITY DEFINER-funksjon.
--
-- Så logikken legges i hm_er_kontor(), og hm_har_tilgang() blir en tynn
-- videresending. Alle femten kallstedene får den nye betydningen uten at en
-- eneste kropp røres.
--
-- Navnet lyver ikke: kommentaren har hele tiden sagt «tilgang til admindelen»,
-- og en prosjektbruker har ikke det. Det er den samme påstanden som før — det er
-- verden som har fått en ny slags bruker.
--
--
-- HVORFOR VILKÅRET ER NEGATIVT
--
-- hm_er_kontor() spør om rollen er FORSKJELLIG FRA 'prosjekt', ikke om den er
-- lik 'admin'. Dermed beholder dagens rad (role = 'admin') tilgangen av seg
-- selv, og det samme gjør 'kontor' og 'lager' som tilgangsmigrasjonen nevner.
-- Ingen datamigrasjon, ingen rekkefølge som kan låse ut den som er innlogget
-- mens fila kjører. Bare den som eksplisitt er satt til 'prosjekt' mister noe,
-- og i dag finnes det ingen slike rader.
-- ═══════════════════════════════════════════════════════════


-- ── 1. Vakta for admindelen ──

create or replace function public.hm_er_kontor()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_super_admin() or exists (
    select 1 from public.system_users
     where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
       -- lower og btrim fordi system_users.role ikke har noen skranke.
       -- Uten dette ville 'Prosjekt', 'PROSJEKT' og 'prosjekt ' alle regnet
       -- som kontor – ett feilklikk eller én import unna full tilgang.
       and btrim(lower(coalesce(role, ''))) <> 'prosjekt'
  );
$$;

comment on function public.hm_er_kontor() is
  'Hører den innloggede til kontoret? Super admin, eller rad i system_users med rolle forskjellig fra prosjekt. Dette er vakta bak lager, priser, ordrer, fakturaer og innstillinger.';

-- BÅDE public OG anon.
--
-- `revoke ... from public` åleine held ikkje. Supabase har
-- `alter default privileges in schema public grant all on functions to anon`,
-- så anon får ein EKSPLISITT grant i det funksjonen blir oppretta, og den
-- overlever at den implisitte PUBLIC-granten blir trekt tilbake.
--
-- Målt på ein base bygd frå desse migrasjonane sto det
-- `{postgres=X/postgres,anon=X/postgres,authenticated=X/postgres}` att på både
-- hm_rolle og hm_har_tilgang etter revoke-en frå 20260812090000.
--
-- Det lak ingenting – utan e-post i JWT-en svarar dei null og usant uansett –
-- men migrasjonen påsto at anon var stengd ute, og det var han ikkje.
revoke all on function public.hm_er_kontor() from public, anon;
grant execute on function public.hm_er_kontor() to authenticated;


-- ── 2. Det gamle navnet peker på det nye ──
--
-- Kroppen byttes, signaturen ikke. De sju policyene og de åtte SECURITY
-- DEFINER-funksjonene som kaller denne, endrer betydning i samme øyeblikk uten
-- at noen av dem er rørt.

create or replace function public.hm_har_tilgang()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.hm_er_kontor();
$$;

comment on function public.hm_har_tilgang() is
  'Alias for hm_er_kontor(). Beholdt fordi sju policyer og åtte SECURITY DEFINER-funksjoner kaller den ved dette navnet; å bytte navn der ville betydd å skrive kroppene om fra hukommelsen. Ny kode bør kalle hm_er_kontor().';


-- ── 3. Rollen avgrenser noe nå ──
--
-- Normaliseres av samme grunn som over: klienten sammenligner svaret med
-- 'prosjekt' for å vite hvor brukeren skal sendes. Sto det 'Prosjekt' i basen,
-- ville hm_er_kontor() (som normaliserer) si nei, mens klienten ikke kjente
-- igjen rollen og lot ham bli stående i adminpanelet med et tomt skjermbilde.

create or replace function public.hm_rolle()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when public.is_super_admin() then 'super_admin'
    else (
      select btrim(lower(role)) from public.system_users
       where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
       limit 1
    )
  end;
$$;

comment on function public.hm_rolle() is
  'Rollen til den innloggede: super_admin, eller role fra system_users. Null uten tilgang. Rollen prosjekt stenger ute fra admindelen og gir i stedet tilgang til egne prosjekter.';


-- ── 4. Stenger anon ute av vaktene, denne gongen på ordentleg ──
--
-- Sjå grunngjevinga over. Dei to eldre funksjonane fekk same halve revoke i
-- 20260812090000, og blir retta her medan vi er i same fila.

revoke all on function public.hm_har_tilgang() from public, anon;
revoke all on function public.hm_rolle() from public, anon;
grant execute on function public.hm_har_tilgang() to authenticated;
grant execute on function public.hm_rolle() to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260903090100_prosjekt_tabellar.sql
-- ══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════
-- Prosjekt, bestilling og mottakskontroll.
--
-- Kjeden går motsatt vei av resten av appen: her kjøpes varer INN til et
-- prosjekt og kjøres rett fra leverandøren ut på byggeplassen.
--
--   plassen melder behov -> kontoret bestiller -> bilen kommer
--                        -> plassen kvitterer mot det bestilte
--
-- EGET LAGER ER IKKE INVOLVERT. Ingen beholdning trekkes ned, ingen
-- pipe_stock_log skrives, ingen faktura berøres. Det er et bevisst skille:
-- pipe_*-tabellene handler om varer firmaet EIER, project_*-tabellene om varer
-- firmaet KJØPER. Å blande dem ville betydd å skru av lagerlogikken i
-- pipe_submit_order og pipe_delete_order for halvparten av radene.
--
-- Navnekonvensjonen er hentet fra basen slik den står: tabeller og kolonner på
-- engelsk som pipe_orders.customer_name, statusverdier på norsk som
-- pipe_orders.status sine 'ny', 'behandlet', 'levert'.
-- ═══════════════════════════════════════════════════════════


-- ------------------------------------------------------------- prosjekt

create table if not exists public.projects (
  id uuid primary key default gen_random_uuid(),
  -- Samme resonnement som order_number: hull i serien er greit, dette er ikke
  -- et regnskapsbilag.
  project_number bigserial not null unique,
  name text not null,
  client text,
  -- Leveringsadressen. Kontoret trenger den når han bestiller hos leverandøren.
  address text,
  status text not null default 'aktiv' check (status in ('aktiv', 'avsluttet')),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create index if not exists idx_projects_status on public.projects (status);

drop trigger if exists trg_projects_updated on public.projects;
create trigger trg_projects_updated
  before update on public.projects
  for each row execute function public.pipe_touch_updated_at();


-- ------------------------------------------------------------- medlemmer
--
-- NØKKELEN ER E-POST, IKKE auth.uid().
--
-- Det er en bevisst videreføring av mønsteret i is_super_admin() og
-- hm_er_kontor(): en person kan settes på et prosjekt FØR han har registrert
-- seg, og tilgangen virker fra første innlogging. Med auth-id som nøkkel måtte
-- kontoen finnes først, og kontoret måtte vente på at folk registrerte seg før
-- han kunne forberede en byggeplass.

create table if not exists public.project_members (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  email text not null,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

-- Unik på e-post i småbokstaver, så samme person ikke kan legges inn to ganger
-- med ulik skrivemåte og bli stående igjen etter én sletting.
create unique index if not exists idx_project_members_unique
  on public.project_members (project_id, lower(email));
create index if not exists idx_project_members_email
  on public.project_members (lower(email));


-- ------------------------------------------------------------- bestillingar

create table if not exists public.project_orders (
  id uuid primary key default gen_random_uuid(),
  order_number bigserial not null unique,
  project_id uuid not null references public.projects(id) on delete cascade,

  -- meldt:   sendt til kontoret
  -- bestilt: kontoret har bestilt hos leverandøren
  -- delvis:  noe er mottatt, noe mangler
  -- mottatt: alt er kvittert
  -- avvist:  kontoret vil ikke bestille
  --
  -- Ingen 'utkast'. Designet nevnte det, men lista blir bygd i nettleseren og
  -- sendt inn hel – det finnes ingen kode som kan produsere en slik rad. En
  -- status ingenting kan skrive er en påstand om appen som ikke er sann, og den
  -- ville dukket opp i filtre og statusmerker uten å bety noe.
  status text not null default 'meldt'
    check (status in ('meldt', 'bestilt', 'delvis', 'mottatt', 'avvist')),

  needed_by date,
  note text,

  requested_by uuid default auth.uid(),
  -- Navnet fryses på raden. Fjernes brukeren fra system_users senere, skal det
  -- fortsatt stå hvem som meldte behovet.
  requested_by_name text,
  requested_at timestamptz,

  -- Kontorets felt
  supplier text,
  supplier_ref text,
  expected_at date,
  ordered_by uuid,
  ordered_at timestamptz,
  office_note text,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_project_orders_project on public.project_orders (project_id, created_at desc);
create index if not exists idx_project_orders_status on public.project_orders (status);

drop trigger if exists trg_project_orders_updated on public.project_orders;
create trigger trg_project_orders_updated
  before update on public.project_orders
  for each row execute function public.pipe_touch_updated_at();


-- ------------------------------------------------------------- linjer
--
-- Linja bærer TO tall. requested_qty er det plassen ba om, ordered_qty er det
-- kontoret faktisk bestilte. Da fanges «kontoret bestilte 40 der plassen ba om
-- 50» uten to ordrebegreper som må holdes i sync.
--
-- Navnet fryses på linja, samme begrunnelse som prisene i pipe_order_lines:
-- endres katalogen i morgen, skal gårsdagens bestilling fortsatt vise hva som
-- faktisk ble bestilt.
--
-- INGEN PRISER HER. Prosjektbrukeren skal ikke se innkjøpspris, og bestillingen
-- er ikke et fakturagrunnlag.

create table if not exists public.project_order_lines (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.project_orders(id) on delete cascade,
  -- Null for fritekstlinje: en kobling, en spesialdel, noe fra en annen
  -- leverandør. Byggeplassen skal ikke måtte ringe fordi katalogen mangler noe.
  pipe_type_id uuid references public.pipe_types(id) on delete set null,
  name text not null,
  dimension text,
  sku text,
  unit text not null default 'stk',
  requested_qty numeric not null check (requested_qty > 0),
  -- Null til kontoret har bestemt seg. 0 betyr strøket.
  ordered_qty numeric check (ordered_qty >= 0),
  line_note text,
  sort_order integer not null default 0
);

create index if not exists idx_project_order_lines_order on public.project_order_lines (order_id);
create index if not exists idx_project_order_lines_type on public.project_order_lines (pipe_type_id);


-- ------------------------------------------------------------- mottak
--
-- Én pulje. En bestilling kan komme i flere omganger, så mottaket er sin egen
-- rad framfor et felt på bestillingen. «Hva mangler fortsatt» er bestilt minus
-- summen av mottatt – utledet ved visning, aldri lagret, så det ikke kan komme
-- i utakt med mottakene.

create table if not exists public.project_receipts (
  id uuid primary key default gen_random_uuid(),
  receipt_number bigserial not null unique,
  order_id uuid not null references public.project_orders(id) on delete cascade,
  received_at timestamptz not null default now(),
  received_by uuid default auth.uid(),
  received_by_name text not null,
  -- Samme rolle som signaturen på et uttak: dokumentasjonen på at varene
  -- faktisk kom, og hvem som sto der.
  signature text,
  note text,
  /*
   * Nøkkel klienten lager FØR den sender.
   *
   * En byggeplass har dårlig dekning. Går skrivingen gjennom, men svaret blir
   * borte på veien, får brukeren en feilmelding og trykker igjen – og uten
   * dette feltet blir det en pulje nummer to med de samme tallene, altså 20
   * mottatt av 10 bestilt. Med nøkkelen svarer det andre forsøket med det
   * samme mottaket som allerede ble skrevet.
   */
  client_ref uuid unique,
  created_at timestamptz not null default now()
);

create index if not exists idx_project_receipts_order on public.project_receipts (order_id, received_at desc);


create table if not exists public.project_receipt_lines (
  id uuid primary key default gen_random_uuid(),
  receipt_id uuid not null references public.project_receipts(id) on delete cascade,
  order_line_id uuid not null references public.project_order_lines(id) on delete cascade,
  received_qty numeric not null check (received_qty >= 0),
  deviation text not null default 'ingen'
    check (deviation in ('ingen', 'mangler', 'skadet', 'feil_vare', 'for_mye')),
  note text
);

create index if not exists idx_project_receipt_lines_receipt on public.project_receipt_lines (receipt_id);
create index if not exists idx_project_receipt_lines_line on public.project_receipt_lines (order_line_id);


-- ═══════════════════════════════════════════════════════════
-- Vaktene
-- ═══════════════════════════════════════════════════════════

-- SECURITY DEFINER fordi den leser project_members, som en prosjektbruker ikke
-- har leserett til på tvers. Uten definer ville hver policy kalt en funksjon som
-- selv blir stoppet av en policy – en rekursjon Postgres avviser.
create or replace function public.hm_er_prosjektmedlem(p_project_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.hm_er_kontor() or exists (
    select 1 from public.project_members m
     where m.project_id = p_project_id
       and lower(m.email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

comment on function public.hm_er_prosjektmedlem(uuid) is
  'Ser den innloggede dette prosjektet? Kontoret ser alle, prosjektbrukeren sine egne.';

revoke all on function public.hm_er_prosjektmedlem(uuid) from public, anon;
grant execute on function public.hm_er_prosjektmedlem(uuid) to authenticated;


-- Her sto hm_kan_endre_bestilling(). Den finnes ikke lenger: da skrivingen ble
-- kontorets alene, hadde ingen policy bruk for den, og en vaktfunksjon som
-- ingen kaller er en vakt man tror man har.


-- ═══════════════════════════════════════════════════════════
-- RLS
--
-- Ingenting her er offentlig. anon får ikke en eneste rad, og får det heller
-- ikke ved et uhell: rettighetene trekkes eksplisitt tilbake under, i tilfelle
-- prosjektets standardrettigheter deler ut noe til anon på nye tabeller.
-- ═══════════════════════════════════════════════════════════

alter table public.projects              enable row level security;
alter table public.project_members       enable row level security;
alter table public.project_orders        enable row level security;
alter table public.project_order_lines   enable row level security;
alter table public.project_receipts      enable row level security;
alter table public.project_receipt_lines enable row level security;

revoke all on public.projects              from anon;
revoke all on public.project_members       from anon;
revoke all on public.project_orders        from anon;
revoke all on public.project_order_lines   from anon;
revoke all on public.project_receipts      from anon;
revoke all on public.project_receipt_lines from anon;

grant select, insert, update, delete on public.projects              to authenticated;
grant select, insert, update, delete on public.project_members       to authenticated;
grant select, insert, update, delete on public.project_orders        to authenticated;
grant select, insert, update, delete on public.project_order_lines   to authenticated;
grant select, insert, update, delete on public.project_receipts      to authenticated;
grant select, insert, update, delete on public.project_receipt_lines to authenticated;

-- Sekvensene: anon ut, authenticated inn.
--
-- `revoke ... from anon` er ikke pedanteri. Supabase deler ut alt på nye
-- sekvenser til anon via default privileges, og `select` på en sekvens røper
-- hvor mange ordrer bedriften har hatt. Står i SAMME fil som tabellene, så
-- filen aldri viser til noe den ikke selv har opprettet.
revoke all on sequence public.projects_project_number_seq         from anon;
revoke all on sequence public.project_orders_order_number_seq     from anon;
revoke all on sequence public.project_receipts_receipt_number_seq from anon;

grant usage, select on sequence public.projects_project_number_seq         to authenticated;
grant usage, select on sequence public.project_orders_order_number_seq     to authenticated;
grant usage, select on sequence public.project_receipts_receipt_number_seq to authenticated;


-- ── prosjekt: se sine egne, bare kontoret kan opprette og endre ──

drop policy if exists "projects les" on public.projects;
create policy "projects les" on public.projects
  for select to authenticated
  using (public.hm_er_prosjektmedlem(id));

drop policy if exists "projects kontor" on public.projects;
create policy "projects kontor" on public.projects
  for all to authenticated
  using (public.hm_er_kontor())
  with check (public.hm_er_kontor());


-- ── medlemmer: bare kontoret styrer hvem som er med ──
--
-- Prosjektbrukeren får se medlemslista på sine egne prosjekter (han skal kunne
-- se hvem andre som er på plassen), men ikke endre den.

drop policy if exists "project_members les" on public.project_members;
create policy "project_members les" on public.project_members
  for select to authenticated
  using (public.hm_er_prosjektmedlem(project_id));

drop policy if exists "project_members kontor" on public.project_members;
create policy "project_members kontor" on public.project_members
  for all to authenticated
  using (public.hm_er_kontor())
  with check (public.hm_er_kontor());


-- ── bestillingar ──

drop policy if exists "project_orders les" on public.project_orders;
create policy "project_orders les" on public.project_orders
  for select to authenticated
  using (public.hm_er_prosjektmedlem(project_id));

/*
 * SKRIVING ER KONTORETS, MED ETT UNNTAK.
 *
 * En tidligere versjon lot prosjektmedlemmer sette inn og endre rader selv, med
 * `using` som krevde status 'meldt' men `with check` som bare krevde
 * medlemskap. Asymmetrien var et hull: `using` prøver den GAMLE raden, so en
 * `update ... set status = 'bestilt'` slapp gjennom — og da kunne plassen sette
 * sin egen ordered_qty først, altså skrive fasiten mottakskontrollen måles mot,
 * og deretter kvittere for den. Hele kjeden uten at kontoret var involvert.
 *
 * Innmelding går nå gjennom project_submit_request, som er SECURITY DEFINER og
 * derfor ikke trenger en insert-policy i det hele tatt. Da er det ingenting
 * igjen plassen må kunne skrive direkte — bortsett fra å trekke tilbake et
 * behov kontoret ennå ikke har bestilt.
 */
drop policy if exists "project_orders skriv" on public.project_orders;
create policy "project_orders skriv" on public.project_orders
  for insert to authenticated
  with check (public.hm_er_kontor());

drop policy if exists "project_orders endre" on public.project_orders;
create policy "project_orders endre" on public.project_orders
  for update to authenticated
  using (public.hm_er_kontor())
  with check (public.hm_er_kontor());

drop policy if exists "project_orders slett" on public.project_orders;
create policy "project_orders slett" on public.project_orders
  for delete to authenticated
  using (
    public.hm_er_kontor()
    or (status = 'meldt' and public.hm_er_prosjektmedlem(project_id))
  );


-- ── linjer: følger bestillingen ──

drop policy if exists "project_order_lines les" on public.project_order_lines;
create policy "project_order_lines les" on public.project_order_lines
  for select to authenticated
  using (exists (
    select 1 from public.project_orders o
     where o.id = order_id and public.hm_er_prosjektmedlem(o.project_id)
  ));

-- Samme resonnement som over: linjene blir skrevet av project_submit_request,
-- og ordered_qty er fasiten. Lot vi plassen skrive her, kunne han sette den
-- selv. Å trekke tilbake et helt behov er nok — linjene følger med i fallet.
drop policy if exists "project_order_lines endre" on public.project_order_lines;
create policy "project_order_lines endre" on public.project_order_lines
  for all to authenticated
  using (public.hm_er_kontor())
  with check (public.hm_er_kontor());


-- ── mottak: skrives gjennom project_submit_receipt, leses av begge ──
--
-- Ingen insert-policy med vilje. Et mottak skal skrives hele eller ikke i det
-- hele tatt, og statusen på bestillingen skal settes i samme transaksjon.
-- Derfor går skrivingen gjennom RPC-en, som er SECURITY DEFINER.

drop policy if exists "project_receipts les" on public.project_receipts;
create policy "project_receipts les" on public.project_receipts
  for select to authenticated
  using (exists (
    select 1 from public.project_orders o
     where o.id = order_id and public.hm_er_prosjektmedlem(o.project_id)
  ));

drop policy if exists "project_receipts kontor" on public.project_receipts;
create policy "project_receipts kontor" on public.project_receipts
  for all to authenticated
  using (public.hm_er_kontor())
  with check (public.hm_er_kontor());

drop policy if exists "project_receipt_lines les" on public.project_receipt_lines;
create policy "project_receipt_lines les" on public.project_receipt_lines
  for select to authenticated
  using (exists (
    select 1 from public.project_receipts r
      join public.project_orders o on o.id = r.order_id
     where r.id = receipt_id and public.hm_er_prosjektmedlem(o.project_id)
  ));

drop policy if exists "project_receipt_lines kontor" on public.project_receipt_lines;
create policy "project_receipt_lines kontor" on public.project_receipt_lines
  for all to authenticated
  using (public.hm_er_kontor())
  with check (public.hm_er_kontor());


-- ═══════════════════════════════════════════════════════════
-- Serverfunksjonene
--
-- To stykker, av samme grunn som pipe_submit_order finnes: skrivingen må være
-- hel eller ikke skje, og vakta må ligge i databasen framfor i grensesnittet.
-- Alt annet – opprette prosjekt, melde behov, legge til linjer – går som
-- vanlige tabellskriv under policyene over.
-- ═══════════════════════════════════════════════════════════


/*
 * Statusen ei bestilling SKAL ha, ut frå linjene sine.
 *
 * Eitt einaste stad, kalla frå både project_mark_ordered og
 * project_submit_receipt. Låg tidlegare som to kopiar, og då kunne dei bli
 * usamde – noko dei faktisk blei: den eine sette 'bestilt' ubetinga og rulla
 * dermed tilbake statusen til ei bestilling som alt var delvis motteken.
 *
 * Berre linjer som faktisk blei tinga tel med. Ei linje kontoret strauk
 * (ordered_qty = 0) skal ikkje halde bestillinga open.
 */
create or replace function public.project_recompute_status(p_order_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
  v_bestilte integer;
  v_uferdige integer;
  v_motteke integer;
begin
  select status into v_status from public.project_orders where id = p_order_id;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  -- 'meldt' og 'avvist' ligg før leveransen og skal ikkje rørast her
  if v_status in ('meldt', 'avvist') then
    return v_status;
  end if;

  select count(*) into v_bestilte
    from public.project_order_lines
   where order_id = p_order_id and coalesce(ordered_qty, 0) > 0;

  if v_bestilte = 0 then
    return v_status;
  end if;

  select
    count(*) filter (where mottatt < l.ordered_qty),
    count(*) filter (where mottatt > 0)
    into v_uferdige, v_motteke
  from public.project_order_lines l
  cross join lateral (
    select coalesce(sum(rl.received_qty), 0) as mottatt
      from public.project_receipt_lines rl
      join public.project_receipts r on r.id = rl.receipt_id
     where rl.order_line_id = l.id and r.order_id = p_order_id
  ) s
  where l.order_id = p_order_id and coalesce(l.ordered_qty, 0) > 0;

  v_status := case
    when v_uferdige = 0 then 'mottatt'
    when v_motteke > 0 then 'delvis'
    else 'bestilt'
  end;

  update public.project_orders set status = v_status where id = p_order_id;
  return v_status;
end;
$$;

revoke all on function public.project_recompute_status(uuid) from public, anon;
grant execute on function public.project_recompute_status(uuid) to authenticated;


-- Kontorets bekreftelse: hva som faktisk ble bestilt.
--
-- Dette er øyeblikket «forventet» får sin verdi. Etter dette er ordered_qty
-- fasiten mottakskontrollen måles mot.
create or replace function public.project_mark_ordered(
  p_order_id uuid,
  p_supplier text default null,
  p_supplier_ref text default null,
  p_expected_at date default null,
  p_lines jsonb default '[]'::jsonb,
  p_office_note text default null
)
returns public.project_orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.project_orders;
  v_line jsonb;
  v_count integer;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  select * into v_order from public.project_orders where id = p_order_id;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  if v_order.status in ('mottatt', 'avvist') then
    raise exception 'Bestillingen er allerede avsluttet';
  end if;

  -- Antallet settes per linje. En linje som ikke er nevnt beholder det den
  -- hadde, så kontoret kan bestille i to omganger uten å nullstille noe.
  for v_line in select * from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb))
  loop
    update public.project_order_lines
       set ordered_qty = greatest((v_line ->> 'ordered_qty')::numeric, 0)
     where id = (v_line ->> 'id')::uuid
       and order_id = p_order_id;
  end loop;

  -- En bestilling uten en eneste bestilt linje er ikke bestilt. Uten denne
  -- sjekken ville den stått som 'bestilt' og straks blitt 'mottatt' ved første
  -- mottak, fordi hver linje trivielt er fullt levert.
  select count(*) into v_count
    from public.project_order_lines
   where order_id = p_order_id and coalesce(ordered_qty, 0) > 0;

  if v_count = 0 then
    raise exception 'Ingen linjer er bestilt';
  end if;

  update public.project_orders
     set
         -- 'meldt' er steget FØR leveransen, og project_recompute_status rører
         -- den ikke. Overgangen meldt -> bestilt må derfor skje her; etterpå
         -- forfiner recompute til 'delvis' eller 'mottatt' hvis det alt finnes
         -- mottak, og lar en bestilling som allerede er delvis stå i fred.
         status = case when status = 'meldt' then 'bestilt' else status end,
         /*
          * DIREKTE TILORDNING, ikke coalesce.
          *
          * Panelet viser alle fire feltene som redigerbare og sender hele
          * skjemaet hver gang. Med coalesce kunne kontoret aldri TØMME et felt:
          * skrev han feil ordrenummer eller feil forventet dato og slettet det,
          * svarte appen «Bestillingen er registrert» — og verdien spratt
          * tilbake. Verst for expected_at, som driver «Skulle vært levert»-
          * varselet både hos plassen og på kontoret.
          *
          * Den som vil beholde en verdi, sender den med. Det gjør panelet.
          */
         supplier = p_supplier,
         supplier_ref = p_supplier_ref,
         expected_at = p_expected_at,
         office_note = p_office_note,
         ordered_by = auth.uid(),
         ordered_at = now()
   where id = p_order_id;

  /*
   * Statusen blir REKNA UT, ikkje sett til 'bestilt'.
   *
   * Kontoret opnar det same panelet for å skrive inn ordrenummeret frå Dahl på
   * ei bestilling som alt er delvis motteken. Sette vi 'bestilt' her, ville
   * mottaka blitt usynlege: plassen mista «mangler 4 m»-lista si, og kontoret
   * såg bestillinga som om ingenting var kome. Først ved neste mottak ville det
   * retta seg.
   */
  perform public.project_recompute_status(p_order_id);

  select * into v_order from public.project_orders where id = p_order_id;
  return v_order;
end;
$$;

revoke all on function public.project_mark_ordered(uuid, text, text, date, jsonb, text) from public, anon;
grant execute on function public.project_mark_ordered(uuid, text, text, date, jsonb, text) to authenticated;


-- Mottakskontrollen.
--
-- Skriver mottaket og linjene i én transaksjon og setter statusen på
-- bestillingen etterpå: 'mottatt' når hver bestilt linje er fullt levert, ellers
-- 'delvis'.
create or replace function public.project_submit_receipt(
  p_order_id uuid,
  p_received_by_name text,
  p_lines jsonb,
  p_signature text default null,
  p_note text default null,
  p_client_ref uuid default null
)
returns public.project_receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.project_orders;
  v_receipt public.project_receipts;
  v_line jsonb;
  v_line_id uuid;
  v_qty numeric;
  v_deviation text;
  v_ordered numeric;
  v_mottatt_for numeric;
  v_skrivne integer := 0;
begin
  /*
   * Same nøkkel to gonger = same mottak.
   *
   * Dekninga på ein byggjeplass er som ho er. Går skrivinga gjennom men svaret
   * blir borte, får brukaren ei feilmelding og trykkjer om att. Utan denne
   * sjekken blei det ei pulje nummer to med dei same tala – 20 mottekne av 10
   * bestilte, og eit falskt 'for_mye' på kjøpet.
   */
  if p_client_ref is not null then
    select * into v_receipt from public.project_receipts where client_ref = p_client_ref;
    if found then
      return v_receipt;
    end if;
  end if;

  select * into v_order from public.project_orders where id = p_order_id;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  if not public.hm_er_prosjektmedlem(v_order.project_id) then
    raise exception 'Ingen tilgang til dette prosjektet' using errcode = '42501';
  end if;

  if v_order.status not in ('bestilt', 'delvis') then
    raise exception 'Bestillingen er ikke bestilt ennå';
  end if;

  if coalesce(trim(p_received_by_name), '') = '' then
    raise exception 'Navn må fylles ut';
  end if;

  if p_lines is null or jsonb_array_length(p_lines) = 0 then
    raise exception 'Ingen linjer å kvittere for';
  end if;

  insert into public.project_receipts (order_id, received_by_name, signature, note, client_ref)
  values (p_order_id, trim(p_received_by_name), nullif(trim(coalesce(p_signature, '')), ''), p_note, p_client_ref)
  returning * into v_receipt;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_line_id := (v_line ->> 'order_line_id')::uuid;
    v_qty := coalesce((v_line ->> 'received_qty')::numeric, 0);
    v_deviation := coalesce(nullif(v_line ->> 'deviation', ''), 'ingen');

    -- Linja må høre til DENNE bestillingen. Uten sjekken kunne en innlogget
    -- prosjektbruker kvittert på en linje i et prosjekt han ikke er med på, ved
    -- å sende en fremmed id gjennom RPC-en.
    select coalesce(ordered_qty, 0) into v_ordered
      from public.project_order_lines
     where id = v_line_id and order_id = p_order_id;

    if not found then
      raise exception 'Linja hører ikke til bestillingen';
    end if;

    if v_qty < 0 then
      raise exception 'Mottatt antall kan ikke være negativt';
    end if;

    -- Hopp over linjer det ikke kom noe på. En tom rad er ikke informasjon.
    if v_qty = 0 and v_deviation = 'ingen' then
      continue;
    end if;

    -- Tel med linjer som alt er skrivne i DETTE mottaket òg (r.id <> v_receipt.id
    -- fanst her før, og då såg ei linje som kom to gonger i p_lines ikkje den
    -- første av dei – så for_mye-overstyringa bomma).
    select coalesce(sum(rl.received_qty), 0) into v_mottatt_for
      from public.project_receipt_lines rl
      join public.project_receipts r on r.id = rl.receipt_id
     where rl.order_line_id = v_line_id and r.order_id = p_order_id;

    -- Mer enn bestilt er lov – det er reell informasjon, på samme måte som at
    -- beholdningen får gå i minus i uttaksdelen. Men det skal aldri se rent ut.
    if v_mottatt_for + v_qty > v_ordered and v_deviation = 'ingen' then
      v_deviation := 'for_mye';
    end if;

    insert into public.project_receipt_lines (receipt_id, order_line_id, received_qty, deviation, note)
    values (v_receipt.id, v_line_id, v_qty, v_deviation, nullif(trim(coalesce(v_line ->> 'note', '')), ''));

    v_skrivne := v_skrivne + 1;
  end loop;

  if v_skrivne = 0 then
    raise exception 'Ingen linjer å kvittere for';
  end if;

  -- Same utrekninga som kontoret sitt kall bruker, så dei to aldri kan bli
  -- usamde om kva statusen skal vere.
  perform public.project_recompute_status(p_order_id);

  return v_receipt;
end;
$$;

revoke all on function public.project_submit_receipt(uuid, text, jsonb, text, text, uuid) from public, anon;
grant execute on function public.project_submit_receipt(uuid, text, jsonb, text, text, uuid) to authenticated;


/*
 * Melder inn eit behov: hovudrada og linjene i éin transaksjon.
 *
 * Låg tidlegare som to skrivingar frå klienten, med ei opprydding som sletta
 * hovudrada dersom linjene feila. Den oppryddinga kunne sjølv feile, og dett
 * nettet mellom dei to rundturane køyrer ho ikkje i det heile – då blir det
 * ståande att ei tom bestilling på kontorets liste som ingen kan fjerne
 * derifrå. Same grunn som pipe_submit_order finst.
 */
create or replace function public.project_submit_request(
  p_project_id uuid,
  p_requested_by_name text,
  p_lines jsonb,
  p_needed_by date default null,
  p_note text default null
)
returns public.project_orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.project_orders;
  v_line jsonb;
  v_i integer := 0;
  v_qty numeric;
begin
  if not public.hm_er_prosjektmedlem(p_project_id) then
    raise exception 'Ingen tilgang til dette prosjektet' using errcode = '42501';
  end if;

  if coalesce(trim(p_requested_by_name), '') = '' then
    raise exception 'Navn må fylles ut';
  end if;

  if p_lines is null or jsonb_array_length(p_lines) = 0 then
    raise exception 'Legg til minst én vare før du melder inn behovet';
  end if;

  insert into public.project_orders
    (project_id, status, requested_by, requested_by_name, requested_at, needed_by, note)
  values
    (p_project_id, 'meldt', auth.uid(), trim(p_requested_by_name), now(), p_needed_by, p_note)
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_qty := (v_line ->> 'requested_qty')::numeric;
    if v_qty is null or v_qty <= 0 then
      raise exception 'Antallet må være større enn null';
    end if;

    insert into public.project_order_lines
      (order_id, pipe_type_id, name, dimension, sku, unit, requested_qty, line_note, sort_order)
    values (
      v_order.id,
      nullif(v_line ->> 'pipe_type_id', '')::uuid,
      coalesce(nullif(trim(v_line ->> 'name'), ''), 'Uten navn'),
      nullif(trim(coalesce(v_line ->> 'dimension', '')), ''),
      nullif(trim(coalesce(v_line ->> 'sku', '')), ''),
      coalesce(nullif(v_line ->> 'unit', ''), 'stk'),
      v_qty,
      nullif(trim(coalesce(v_line ->> 'line_note', '')), ''),
      v_i
    );
    v_i := v_i + 1;
  end loop;

  return v_order;
end;
$$;

revoke all on function public.project_submit_request(uuid, text, jsonb, date, text) from public, anon;
grant execute on function public.project_submit_request(uuid, text, jsonb, date, text) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260903090200_katalog_utan_innkjopspris.sql
-- ══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════
-- Innkjøpsprisen ut av det offentlige.
--
-- Verifisert mot den levende basen 3. september 2026, med anon-nøkkelen og
-- uten innlogging:
--
--   GET /rest/v1/pipe_types?select=name,price,cost_price   ->  200
--       Overvannsrør X-Stream SN8   price 103   cost_price 66.7
--   GET /rest/v1/pipe_settings?select=markup_percent       ->  200
--       markup_percent 55
--
-- Enhver besøkende kunne lese netto innkjøpspris fra Dahl og påslaget, og
-- dermed regne ut dekningsbidraget per meter.
--
-- Dette er eldre enn prosjektdelen – «pipe_types read» har stått som
-- `for select using (true)` siden 20260810100000_rorlager_init.sql. Men det
-- rettes her, fordi rollen 'prosjekt' ellers ville vært ren pynt: en
-- byggeplassbruker som ikke skal se innkjøpspriser kunne bare logget ut og lest
-- dem som anonym.
--
--
-- HVORFOR EN VISNING OG IKKE KOLONNERETTIGHETER
--
-- RLS er radbasert og kan ikke skjule en kolonne. Kolonnerettigheter kan, men
-- de deles ut per databaserolle, og både kontorbrukeren og prosjektbrukeren er
-- `authenticated` – de kan altså ikke skilles der. En visning uten kolonnen er
-- det eneste som treffer riktig.
--
-- Visningen kjører med eierens rettigheter (security_invoker er av som
-- standard) og går derfor utenom RLS på pipe_types. Det er nettopp poenget, og
-- det er trygt her: visningen har ingen rader som skal skjules for noen. Hele
-- katalogen er offentlig – det er de to tallene som ikke er det.
--
-- Ingen where-klausul, så utvalget er nøyaktig som før. `active` er med som
-- kolonne og filtreres i klienten, slik det alltid har blitt gjort.
-- ═══════════════════════════════════════════════════════════


-- ── 1. Katalogen, uten cost_price ──

create or replace view public.pipe_catalog as
  select
    id, category_id, name, dimension, sku, qr_slug, unit,
    price, stock, low_stock_threshold, location, color, description,
    active, sort_order, created_at, updated_at
  from public.pipe_types;

comment on view public.pipe_catalog is
  'Katalogen slik kunder og prosjektbrukere ser den. cost_price er med vilje ikke med – den er kontorets. Kjører med eierens rettigheter, så den når fram uten lesepolicy på pipe_types.';


-- ── 2. Innstillingene, uten markup_percent ──

create or replace view public.pipe_public_settings as
  select
    id, company_name, org_number, address, phone, email,
    intro_text, pickup_note, show_prices, require_phone, require_signature,
    vat_rate, updated_at
  from public.pipe_settings;

comment on view public.pipe_public_settings is
  'Innstillingene kundeflyten trenger. markup_percent er ikke med – påslaget er ikke kundens sak.';


-- ── 3. Steng basistabellene ──
--
-- Rekkefølgen er med vilje: visningene finnes FØR lesetilgangen tas bort, så
-- det ikke er et øyeblikk der katalogen er utilgjengelig for kundeflyten.

/*
 * REKKEFØLGEN ER IKKE VALGFRI: revoke FØR grant.
 *
 * `grant select` legger bare til. Supabase har
 * `alter default privileges in schema public grant all on tables to anon`, og
 * det gjelder VISNINGER også — så anon fikk hele settet i det visningen ble
 * opprettet:
 *
 *   pipe_catalog: {postgres=arwdDxtm/postgres,anon=arwdDxtm/postgres,...}
 *
 * En visning uten security_invoker kjører med eierens rettigheter, og eieren
 * er `postgres` med rolbypassrls. Det gjelder ikke bare lesing: en anonym
 * `DELETE FROM pipe_catalog` slo rett gjennom til pipe_types og tømte
 * katalogen. Verifisert mot en base bygd fra disse migrasjonene — 0 rader
 * igjen — og PostgREST ville rutet det som ett kall med den offentlige
 * anon-nøkkelen.
 *
 * Visningen skal bare kunne LESES. Da må alt annet tas bort først.
 */
revoke all on public.pipe_catalog         from anon, authenticated;
revoke all on public.pipe_public_settings from anon, authenticated;

grant select on public.pipe_catalog         to anon, authenticated;
grant select on public.pipe_public_settings to anon, authenticated;

-- `revoke select` alene ville latt INSERT, UPDATE, DELETE og TRUNCATE stå
-- igjen. RLS stopper de tre første, men RLS dekker ikke TRUNCATE.
revoke all on public.pipe_types    from anon;
revoke all on public.pipe_settings from anon;

-- Samme mangel fra 20260810100100: disse to fikk aldri noen tilbaketrekking.
-- Å tømme dem ville låst ute hele kontoret.
revoke all on public.system_users from anon;
revoke all on public.super_admins from anon;

-- Kategoriene SKAL være lesbare for kunden, men satt igjen med hele settet
-- (INSERT, UPDATE, DELETE, TRUNCATE) fordi de ikke trengte en visning. Samme
-- resonnement som over: RLS stopper de tre første, men ikke TRUNCATE.
revoke all on public.pipe_categories from anon;
grant select on public.pipe_categories to anon;

-- Policyene som slapp alle inn. Etter dette er det bare «pipe_types admin» og
-- «pipe_settings admin» igjen, og de spør hm_har_tilgang() – som nå betyr
-- kontoret. Prosjektbrukeren leser katalogen gjennom visningen som alle andre.
drop policy if exists "pipe_types read"    on public.pipe_types;
drop policy if exists "pipe_settings read" on public.pipe_settings;


-- ── 4. Sekvensen anon ikke trenger ──
--
-- `grant usage, select on sequence pipe_orders_order_number_seq to anon` sto i
-- init-migrasjonen. Innsettingen skjer inne i pipe_submit_order, som er
-- SECURITY DEFINER og kjører med eierens rettigheter, så anon har aldri trengt
-- den. `select` på sekvensen røper hvor mange uttak bedriften har hatt.
--
-- Jeg har ikke klart å vise en utnyttelsesvei gjennom PostgREST, så dette er
-- ryddighet, ikke en tetting av noe åpent. Men grunnrettigheten er feil, og
-- `setval` fra rå SQL ville rotet til nummerserien.

-- Berre pipe_*-sekvensene her. Prosjektsekvensene blir trukket tilbake i
-- migrasjonen som oppretter dem — en fil skal ikke kunne feile på et objekt
-- den ikke selv lager.
revoke all on sequence public.pipe_orders_order_number_seq     from anon;
revoke all on sequence public.pipe_invoices_invoice_number_seq from anon;

-- ══════════════════════════════════════════════════════════════════════
-- 20260903091000_epost_utan_store_bokstavar.sql
-- ══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════
-- Én person, én rad — uansett store bokstaver.
--
-- system_users.email har `unique`, som er BOKSTAVFØLSOM. Men hver eneste
-- oppslagsfunksjon slår opp med lower():
--
--   is_super_admin()        lower(email) = lower(auth.jwt() ->> 'email')
--   hm_er_kontor()          samme
--   hm_rolle()              samme, og med `limit 1` uten `order by`
--   hm_er_prosjektmedlem()  samme, mot project_members
--
-- Fantes både 'Ola@Firma.no' og 'ola@firma.no', ville den unike skranken sluppet
-- begge gjennom, og hm_er_kontor() bruker `exists(...)` — én rad med rolle ulik
-- 'prosjekt' er nok til full kontortilgang. En nedgradering til 'prosjekt' på
-- den ene raden ville altså ikke bitt. Og hm_rolle() kunne svart hva som helst
-- av de to.
--
-- Ingen kjent vei inn i dag: alt som skriver tvinger små bokstaver. Men
-- skranken sier noe annet enn oppslaget gjør, og i en base som kan deles med en
-- annen app er det ikke en forskjell man vil leve med.
-- ═══════════════════════════════════════════════════════════


-- ── 1. Normaliser det som finnes ──
--
-- Bare rader der en småskrevet variant IKKE allerede finnes. Ellers ville
-- oppdateringen kollidert med den unike skranken og veltet hele migrasjonen —
-- og en migrasjon som kan feile på data er ikke en migrasjon, det er en felle.

update public.system_users s
   set email = lower(email)
 where email <> lower(email)
   and not exists (
     select 1 from public.system_users t
      where t.id <> s.id and t.email = lower(s.email)
   );

update public.project_members m
   set email = lower(email)
 where email <> lower(email)
   and not exists (
     select 1 from public.project_members t
      where t.id <> m.id and t.project_id = m.project_id and lower(t.email) = lower(m.email)
   );


-- ── 2. Skranken som stemmer med oppslaget ──
--
-- Kommer den ikke opp, står det igjen dubletter fra før migrasjonen. Da vil
-- Postgres si det, og de må ryddes for hånd — det er riktigere enn å gjette
-- hvilken av dem som er den ekte.

create unique index if not exists idx_system_users_epost_lower
  on public.system_users (lower(email));

comment on index public.idx_system_users_epost_lower is
  'Én rad per person. Den vanlige unique-skranken på email er bokstavfølsom, mens hm_er_kontor() og hm_rolle() slår opp med lower() — uten denne kunne samme person hatt to rader med ulik rolle.';

-- ══════════════════════════════════════════════════════════════════════
-- 20260903092000_mottaksbilde.sql
-- ══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════
-- Bildedokumentasjon på mottakskontrollen.
--
-- Bildet er det som avgjør en reklamasjon. Ord mot ord om en sprukken palle
-- blir fort dyrt, og fotografiet er det eneste som ikke kan bestrides i
-- ettertid.
--
--
-- BILDENE ER PERSONOPPLYSNINGER
--
-- Et bilde fra en byggeplass kan vise folk. Derfor:
--
--   * Bøtta er PRIVAT. Ingen offentlige URL-er, bare signerte lenker med kort
--     levetid. En offentlig bøtte ville lagt bildene åpent på nettet for den
--     som gjettet stien.
--   * Tilgangen følger prosjektet. Den som ikke er på prosjektet, ser ikke
--     bildene — hverken gjennom appen eller direkte mot Storage.
--   * Stien starter med prosjekt-id, nettopp så policyen kan avgjøre tilgang
--     uten å slå opp i en tabell.
--
-- Personvernerklæringen er oppdatert i samme slengen. Det er ikke en formalitet:
-- informasjonsplikten gjelder når opplysningene samles inn, ikke etterpå.
--
--
-- HVORFOR STIEN BRUKER client_ref
--
-- Bildene lastes opp FØR mottaket finnes — brukeren skal se dem før han
-- kvitterer. Da finnes det ingen receipt_id å legge dem under. client_ref er
-- laget i nettleseren før første forsøk og er allerede nøkkelen som gjør
-- innsendingen idempotent, så den fungerer som mappe også.
-- ═══════════════════════════════════════════════════════════


-- ── 1. Bildene som hører til et mottak ──

create table if not exists public.project_receipt_photos (
  id uuid primary key default gen_random_uuid(),
  receipt_id uuid not null references public.project_receipts(id) on delete cascade,
  /** Sti i bøtta: <project_id>/<client_ref>/<filnavn> */
  path text not null unique,
  created_at timestamptz not null default now()
);

create index if not exists idx_project_receipt_photos_receipt
  on public.project_receipt_photos (receipt_id);

alter table public.project_receipt_photos enable row level security;

revoke all on public.project_receipt_photos from anon;
grant select, insert, delete on public.project_receipt_photos to authenticated;

drop policy if exists "project_receipt_photos les" on public.project_receipt_photos;
create policy "project_receipt_photos les" on public.project_receipt_photos
  for select to authenticated
  using (exists (
    select 1
      from public.project_receipts r
      join public.project_orders o on o.id = r.order_id
     where r.id = receipt_id and public.hm_er_prosjektmedlem(o.project_id)
  ));

-- Skriving går gjennom project_submit_receipt, som er SECURITY DEFINER.
drop policy if exists "project_receipt_photos kontor" on public.project_receipt_photos;
create policy "project_receipt_photos kontor" on public.project_receipt_photos
  for all to authenticated
  using (public.hm_er_kontor())
  with check (public.hm_er_kontor());


-- ── 2. Grunnen til at bildet mangler ──
--
-- Bilde er påkrevd, men dekningen på en byggeplass er som den er. Går
-- opplastingen ikke gjennom, skal ikke hele leveransen stoppe opp mens
-- sjåføren venter — plassen krysser av og skriver hvorfor, og kontoret ser at
-- bildet mangler og av hvilken grunn.
--
-- Et påkrevd felt som ikke kan omgås blir omgått på andre måter: da kvitterer
-- ingen, eller de kvitterer for tidlig fra et sted med dekning.

alter table public.project_receipts
  add column if not exists no_photo_reason text;

comment on column public.project_receipts.no_photo_reason is
  'Satt når mottaket ble registrert uten bilde. Enten dette eller minst ett bilde må finnes — se project_submit_receipt.';


-- ── 3. Bøtta ──
--
-- public = false. Dette er hele personvernstiltaket: uten det ville hvem som
-- helst med stien kunnet hente bildet uten innlogging.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('mottak-bilder', 'mottak-bilder', false, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false,
      file_size_limit = 8388608,
      allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];


-- ── 4. Hvem som kommer til bildene ──
--
-- storage.foldername(name) gir stien som array. Første ledd er prosjekt-id, og
-- det er nok til å avgjøre tilgang uten et tabelloppslag.
--
-- Merk at dette gjelder direkte mot Storage-API-et, ikke bare gjennom appen.
-- En prosjektbruker som gjetter stien til et annet prosjekt får ingenting.

-- I en DO-blokk med vilje.
--
-- storage.objects eies av supabase_storage_admin, ikke av rollen SQL Editor
-- kjører som. Det pleier å gå bra — Supabase gir postgres rett til å styre
-- policyer der, og det er den dokumenterte framgangsmåten — men går det ikke,
-- skal ikke HELE skjemaet rulle tilbake på grunn av det.
--
-- Feiler den, er tilstanden trygg, ikke utrygg: en bøtte uten policyer er
-- utilgjengelig for alle andre enn service_role. Men da virker ikke
-- opplastingen, og meldingen under sier hva som må gjøres.

do $$
begin
  drop policy if exists "mottaksbilde les" on storage.objects;
  create policy "mottaksbilde les" on storage.objects
    for select to authenticated
    using (
      bucket_id = 'mottak-bilder'
      and public.hm_er_prosjektmedlem(((storage.foldername(name))[1])::uuid)
    );

  drop policy if exists "mottaksbilde skriv" on storage.objects;
  create policy "mottaksbilde skriv" on storage.objects
    for insert to authenticated
    with check (
      bucket_id = 'mottak-bilder'
      and public.hm_er_prosjektmedlem(((storage.foldername(name))[1])::uuid)
    );

  -- Sletting er kontorets. Plassen skal ikke kunne fjerne dokumentasjon i
  -- ettertid — det er nettopp derfor bildet er der.
  drop policy if exists "mottaksbilde slett" on storage.objects;
  create policy "mottaksbilde slett" on storage.objects
    for delete to authenticated
    using (bucket_id = 'mottak-bilder' and public.hm_er_kontor());

exception when insufficient_privilege or wrong_object_type then
  raise warning 'Fikk ikke satt policyene på storage.objects (%). Alt annet er på plass, men bildeopplasting vil ikke virke før de er laget. Se README under «Bilde i mottakskontrollen».', sqlerrm;
end $$;


-- ── 5. Kravet håndheves i databasen ──
--
-- Ikke bare i grensesnittet. En klient kan alltid la være å sende feltet, og et
-- krav som bare finnes i React er ikke et krav.

create or replace function public.project_submit_receipt(
  p_order_id uuid,
  p_received_by_name text,
  p_lines jsonb,
  p_signature text default null,
  p_note text default null,
  p_client_ref uuid default null,
  p_photos text[] default null,
  p_no_photo_reason text default null
)
returns public.project_receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.project_orders;
  v_receipt public.project_receipts;
  v_line jsonb;
  v_line_id uuid;
  v_qty numeric;
  v_deviation text;
  v_ordered numeric;
  v_mottatt_for numeric;
  v_skrivne integer := 0;
  v_bilde text;
  v_grunn text;
begin
  -- Same nøkkel to gonger = same mottak. Se 20260903090100.
  if p_client_ref is not null then
    select * into v_receipt from public.project_receipts where client_ref = p_client_ref;
    if found then
      return v_receipt;
    end if;
  end if;

  select * into v_order from public.project_orders where id = p_order_id;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  if not public.hm_er_prosjektmedlem(v_order.project_id) then
    raise exception 'Ingen tilgang til dette prosjektet' using errcode = '42501';
  end if;

  if v_order.status not in ('bestilt', 'delvis') then
    raise exception 'Bestillingen er ikke bestilt ennå';
  end if;

  if coalesce(trim(p_received_by_name), '') = '' then
    raise exception 'Navn må fylles ut';
  end if;

  if p_lines is null or jsonb_array_length(p_lines) = 0 then
    raise exception 'Ingen linjer å kvittere for';
  end if;

  -- Bilde, eller en grunn til at det mangler. Aldri ingen av delene.
  v_grunn := nullif(trim(coalesce(p_no_photo_reason, '')), '');
  if coalesce(array_length(p_photos, 1), 0) = 0 and v_grunn is null then
    raise exception 'Legg ved minst ett bilde, eller skriv hvorfor det ikke lot seg gjøre';
  end if;

  insert into public.project_receipts
    (order_id, received_by_name, signature, note, client_ref, no_photo_reason)
  values (
    p_order_id,
    trim(p_received_by_name),
    nullif(trim(coalesce(p_signature, '')), ''),
    p_note,
    p_client_ref,
    v_grunn
  )
  returning * into v_receipt;

  foreach v_bilde in array coalesce(p_photos, array[]::text[])
  loop
    -- Stien må ligge under prosjektet mottaket hører til. Uten sjekken kunne
    -- en klient knyttet et bilde fra et annet prosjekt til sitt eget mottak.
    if v_bilde not like v_order.project_id::text || '/%' then
      raise exception 'Bildet hører ikke til dette prosjektet';
    end if;

    insert into public.project_receipt_photos (receipt_id, path)
    values (v_receipt.id, v_bilde)
    on conflict (path) do nothing;
  end loop;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_line_id := (v_line ->> 'order_line_id')::uuid;
    v_qty := coalesce((v_line ->> 'received_qty')::numeric, 0);
    v_deviation := coalesce(nullif(v_line ->> 'deviation', ''), 'ingen');

    select coalesce(ordered_qty, 0) into v_ordered
      from public.project_order_lines
     where id = v_line_id and order_id = p_order_id;

    if not found then
      raise exception 'Linja hører ikke til bestillingen';
    end if;

    if v_qty < 0 then
      raise exception 'Mottatt antall kan ikke være negativt';
    end if;

    if v_qty = 0 and v_deviation = 'ingen' then
      continue;
    end if;

    select coalesce(sum(rl.received_qty), 0) into v_mottatt_for
      from public.project_receipt_lines rl
      join public.project_receipts r on r.id = rl.receipt_id
     where rl.order_line_id = v_line_id and r.order_id = p_order_id;

    if v_mottatt_for + v_qty > v_ordered and v_deviation = 'ingen' then
      v_deviation := 'for_mye';
    end if;

    insert into public.project_receipt_lines (receipt_id, order_line_id, received_qty, deviation, note)
    values (v_receipt.id, v_line_id, v_qty, v_deviation, nullif(trim(coalesce(v_line ->> 'note', '')), ''));

    v_skrivne := v_skrivne + 1;
  end loop;

  if v_skrivne = 0 then
    raise exception 'Ingen linjer å kvittere for';
  end if;

  perform public.project_recompute_status(p_order_id);

  return v_receipt;
end;
$$;

revoke all on function public.project_submit_receipt(uuid, text, jsonb, text, text, uuid, text[], text) from public, anon;
grant execute on function public.project_submit_receipt(uuid, text, jsonb, text, text, uuid, text[], text) to authenticated;

-- Den gamle signaturen ville ellers blitt liggende igjen som en vei rundt
-- bildekravet.
drop function if exists public.project_submit_receipt(uuid, text, jsonb, text, text, uuid);

-- ══════════════════════════════════════════════════════════════════════
-- 20260903093000_rolle_og_rekkefolge.sql
-- ══════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════
-- To feil funnet i gjennomgangen 3. september 2026.
-- ═══════════════════════════════════════════════════════════


-- ── 1. En rolle med tabulator var kontor ──
--
-- hm_er_kontor() spurte `btrim(lower(role)) <> 'prosjekt'`. Postgres `btrim()`
-- med standardargument fjerner BARE mellomrom — ikke tab, ikke linjeskift, ikke
-- hardt mellomrom. Så 'prosjekt' med en tab bak ble regnet som noe annet enn
-- 'prosjekt', altså som KONTOR, med full tilgang til fakturagrunnlag,
-- innkjøpspriser og lager.
--
-- Edge-funksjonen normaliserer med JS `.trim()`, som fjerner tab. Men det
-- forsvaret gjelder bare den ene veien inn. En rad lagt inn fra SQL Editor,
-- fra et importskript, eller fra en framtidig kodevei, ville ikke vært dekket.
-- Databasen skal ikke være avhengig av at klienten oppfører seg.
--
-- Skranken på system_users.role finnes ikke, og skal heller ikke legges til her:
-- den ville låst inn dagens fire rollenavn og veltet på en femte. Det er
-- SAMMENLIGNINGEN som skal tåle det den får.

create or replace function public.hm_er_kontor()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_super_admin() or exists (
    select 1 from public.system_users
     where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
       /*
        * HVITELISTE, IKKE «alt som ikke er prosjekt».
        *
        * Det negative vilkåret var feil vei. Først tålte det ikke tabulator,
        * så ikke hardt mellomrom — og selv etter at alt utenom a–z ble
        * strippet, ga en kyrillisk «о» i «prоsjekt» fortsatt KONTOR. Enhver
        * negativ formulering må kjenne hver eneste måte å skrive 'prosjekt'
        * på; en positiv trenger bare kjenne rollene som faktisk gir tilgang.
        *
        * Prisen er at en ny kontorrolle krever en migrasjon. Det er riktig
        * pris: en rolle ingen har tenkt på skal ikke gi tilgang til
        * fakturagrunnlag og innkjøpspriser fordi den tilfeldigvis ikke het
        * 'prosjekt'.
        */
       and regexp_replace(lower(coalesce(role, '')), '[^a-z]', '', 'g') in ('admin', 'kontor', 'lager')
  );
$$;

create or replace function public.hm_rolle()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when public.is_super_admin() then 'super_admin'
    else (
      -- NØYAKTIG samme normalisering som hm_er_kontor().
      --
      -- Klassene var ulike: `[^a-z]` her mot `[^a-z_]` der. En rolle med
      -- understrek — «pro_sjekt», «prosjekt_» — ga da hm_er_kontor()=usann i
      -- basen, mens klienten sammenlignet svaret mot «prosjekt», ikke fikk
      -- treff, og trodde han var kontor. Brukeren ble låst inne i et tomt
      -- adminpanel og kom aldri til prosjektet sitt.
      select regexp_replace(lower(role), '[^a-z]', '', 'g') from public.system_users
       where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
       limit 1
    )
  end;
$$;

revoke all on function public.hm_er_kontor() from public, anon;
revoke all on function public.hm_rolle() from public, anon;
grant execute on function public.hm_er_kontor() to authenticated;
grant execute on function public.hm_rolle() to authenticated;


-- ── 2. Idempotenssjekken sto før tilgangssjekken ──
--
-- project_submit_receipt slo opp client_ref FØR den sjekket at den innloggede
-- er medlem av prosjektet, og returnerte hele kvitteringsraden hvis nøkkelen
-- fantes — navn, signatur og notat fra et prosjekt kalleren ikke er med på.
--
-- Praktisk vanskelig å utnytte: client_ref er en tilfeldig uuid som aldri
-- forlater nettleseren til den som lagde den. Men rekkefølgen er feil, og en
-- rekkefølge som er feil av tilfeldige grunner blir riktig av tilfeldige
-- grunner neste gang noen skriver om funksjonen.
--
-- Sjekken flyttes ned. Kroppen er ellers ordrett den samme.

create or replace function public.project_submit_receipt(
  p_order_id uuid,
  p_received_by_name text,
  p_lines jsonb,
  p_signature text default null,
  p_note text default null,
  p_client_ref uuid default null,
  p_photos text[] default null,
  p_no_photo_reason text default null
)
returns public.project_receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.project_orders;
  v_receipt public.project_receipts;
  v_line jsonb;
  v_line_id uuid;
  v_qty numeric;
  v_deviation text;
  v_ordered numeric;
  v_mottatt_for numeric;
  v_skrivne integer := 0;
  v_bilde text;
  v_bilete integer := 0;
  v_grunn text;
begin
  /*
   * SAMME SVAR PÅ «finnes ikke» OG «ikke din».
   *
   * To ulike meldinger gjorde funksjonen til et orakel: en ikke-medlem fikk
   * «Fant ikke bestillingen» for en oppdiktet id, men «Ingen tilgang» for en
   * ekte — og kunne dermed bekrefte at en ordre-id finnes.
   *
   * Lav alvorlighet, siden uuid-er ikke lar seg gjette. Men et orakel er
   * gratis å fjerne, og den som gjetter riktig skal ikke få vite det.
   */
  select * into v_order from public.project_orders where id = p_order_id;
  if not found or not public.hm_er_prosjektmedlem(v_order.project_id) then
    raise exception 'Fant ikke bestillingen' using errcode = '42501';
  end if;

  -- Same nøkkel to gonger = same mottak. Sjå 20260903090100.
  if p_client_ref is not null then
    select * into v_receipt from public.project_receipts
     where client_ref = p_client_ref and order_id = p_order_id;
    if found then
      return v_receipt;
    end if;
  end if;

  if v_order.status not in ('bestilt', 'delvis') then
    raise exception 'Bestillingen er ikke bestilt ennå';
  end if;

  if coalesce(trim(p_received_by_name), '') = '' then
    raise exception 'Navn må fylles ut';
  end if;

  if p_lines is null or jsonb_array_length(p_lines) = 0 then
    raise exception 'Ingen linjer å kvittere for';
  end if;

  v_grunn := nullif(trim(coalesce(p_no_photo_reason, '')), '');

  insert into public.project_receipts
    (order_id, received_by_name, signature, note, client_ref, no_photo_reason)
  values (
    p_order_id,
    trim(p_received_by_name),
    nullif(trim(coalesce(p_signature, '')), ''),
    p_note,
    p_client_ref,
    v_grunn
  )
  returning * into v_receipt;

  foreach v_bilde in array coalesce(p_photos, array[]::text[])
  loop
    if v_bilde is null then
      raise exception 'Tom bildesti';
    end if;

    /*
     * HELE stien må ha rett form, ikke bare begynne riktig.
     *
     * En ren prefikssjekk godtok «<prosjekt>/../<annet-prosjekt>/x.jpg». Det
     * brøt ingenting i dag, fordi Storage lagrer nøkkelen bokstavelig og
     * policyen leser samme første ledd — men vakta LESER som en prefikssjekk
     * uten å være det, og den dagen noe normaliserer stien (en S3-klient, et
     * ryddeskript) blir det en traversering.
     */
    if v_bilde !~ ('^' || v_order.project_id::text || '/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$') then
      raise exception 'Bildet hører ikke til dette prosjektet';
    end if;

    /*
     * FILA MÅ FAKTISK FINNES.
     *
     * Kravet talte tidligere bare elementer i et array, og løkka sjekket bare
     * teksten. En klient som ville slippe unna bildekravet trengte ikke laste
     * opp noe i det hele tatt — det holdt å dikte opp en sti.
     */
    if not exists (
      select 1 from storage.objects
       where bucket_id = 'mottak-bilder' and name = v_bilde
    ) then
      raise exception 'Fant ikke bildet. Prøv å laste det opp på nytt.';
    end if;

    insert into public.project_receipt_photos (receipt_id, path)
    values (v_receipt.id, v_bilde)
    on conflict (path) do nothing;

    /*
     * BARE RADER SOM FAKTISK BLEI SKRIVNE.
     *
     * `on conflict do nothing` set FOUND til usann når rada alt fanst. Utan
     * denne sjekken talde løkka FORSØK, og eit mottak som sende ein sti ein
     * annan alt hadde brukt enda opp med null bilete og null grunn — altså
     * nøyaktig den invarianten kravet skulle halde oppe.
     */
    if found then
      v_bilete := v_bilete + 1;
    end if;
  end loop;

  /*
   * Etter løkka, ikke før.
   *
   * `on conflict do nothing` gjorde at et mottak som sendte en sti som allerede
   * var brukt, endte med NULL bilder og NULL grunn — invarianten «enten bilde
   * eller grunn» holdt ikke. Nå telles det som faktisk ble skrevet.
   */
  if v_bilete = 0 and v_grunn is null then
    raise exception 'Legg ved minst ett bilde, eller skriv hvorfor det ikke lot seg gjøre';
  end if;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_line_id := (v_line ->> 'order_line_id')::uuid;
    v_qty := coalesce((v_line ->> 'received_qty')::numeric, 0);
    v_deviation := coalesce(nullif(v_line ->> 'deviation', ''), 'ingen');

    select coalesce(ordered_qty, 0) into v_ordered
      from public.project_order_lines
     where id = v_line_id and order_id = p_order_id;

    if not found then
      raise exception 'Linja hører ikke til bestillingen';
    end if;

    if v_qty < 0 then
      raise exception 'Mottatt antall kan ikke være negativt';
    end if;

    if v_qty = 0 and v_deviation = 'ingen' then
      continue;
    end if;

    select coalesce(sum(rl.received_qty), 0) into v_mottatt_for
      from public.project_receipt_lines rl
      join public.project_receipts r on r.id = rl.receipt_id
     where rl.order_line_id = v_line_id and r.order_id = p_order_id;

    if v_mottatt_for + v_qty > v_ordered and v_deviation = 'ingen' then
      v_deviation := 'for_mye';
    end if;

    insert into public.project_receipt_lines (receipt_id, order_line_id, received_qty, deviation, note)
    values (v_receipt.id, v_line_id, v_qty, v_deviation, nullif(trim(coalesce(v_line ->> 'note', '')), ''));

    v_skrivne := v_skrivne + 1;
  end loop;

  if v_skrivne = 0 then
    raise exception 'Ingen linjer å kvittere for';
  end if;

  perform public.project_recompute_status(p_order_id);

  return v_receipt;
end;
$$;

revoke all on function public.project_submit_receipt(uuid, text, jsonb, text, text, uuid, text[], text) from public, anon;
grant execute on function public.project_submit_receipt(uuid, text, jsonb, text, text, uuid, text[], text) to authenticated;


-- ── 3. Et avsluttet prosjekt tar ikke imot nye behov ──
--
-- project_submit_request sjekket bare medlemskap, ikke status. Byggeplasslista
-- viste heller ingen forskjell på et aktivt og et avsluttet prosjekt — de sto
-- bare lenger ned. Formannen scroller, ser et prosjekt som ser helt normalt ut,
-- melder inn tolv varer, og de blir bestilt til en ferdig jobb.
--
-- Merket i grensesnittet er rettet samtidig, men det er dette som er vakta:
-- lista kan alltid være foreldet i det trykket skjer.

create or replace function public.project_submit_request(
  p_project_id uuid,
  p_requested_by_name text,
  p_lines jsonb,
  p_needed_by date default null,
  p_note text default null
)
returns public.project_orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.project_orders;
  v_line jsonb;
  v_i integer := 0;
  v_qty numeric;
  v_status text;
begin
  if not public.hm_er_prosjektmedlem(p_project_id) then
    raise exception 'Ingen tilgang til dette prosjektet' using errcode = '42501';
  end if;

  select status into v_status from public.projects where id = p_project_id;
  if not found then
    raise exception 'Fant ikke prosjektet';
  end if;
  if v_status <> 'aktiv' then
    raise exception 'Prosjektet er avsluttet. Ta kontakt med kontoret.';
  end if;

  if coalesce(trim(p_requested_by_name), '') = '' then
    raise exception 'Navn må fylles ut';
  end if;

  if p_lines is null or jsonb_array_length(p_lines) = 0 then
    raise exception 'Legg til minst én vare før du melder inn behovet';
  end if;

  insert into public.project_orders
    (project_id, status, requested_by, requested_by_name, requested_at, needed_by, note)
  values
    (p_project_id, 'meldt', auth.uid(), trim(p_requested_by_name), now(), p_needed_by, p_note)
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_qty := (v_line ->> 'requested_qty')::numeric;
    if v_qty is null or v_qty <= 0 then
      raise exception 'Antallet må være større enn null';
    end if;

    insert into public.project_order_lines
      (order_id, pipe_type_id, name, dimension, sku, unit, requested_qty, line_note, sort_order)
    values (
      v_order.id,
      nullif(v_line ->> 'pipe_type_id', '')::uuid,
      coalesce(nullif(trim(v_line ->> 'name'), ''), 'Uten navn'),
      nullif(trim(coalesce(v_line ->> 'dimension', '')), ''),
      nullif(trim(coalesce(v_line ->> 'sku', '')), ''),
      coalesce(nullif(v_line ->> 'unit', ''), 'stk'),
      v_qty,
      nullif(trim(coalesce(v_line ->> 'line_note', '')), ''),
      v_i
    );
    v_i := v_i + 1;
  end loop;

  return v_order;
end;
$$;

revoke all on function public.project_submit_request(uuid, text, jsonb, date, text) from public, anon;
grant execute on function public.project_submit_request(uuid, text, jsonb, date, text) to authenticated;


-- ── 4. project_recompute_status var åpen for alle innloggede ──
--
-- Den er SECURITY DEFINER, hadde `grant execute ... to authenticated`, og —
-- i motsetning til hver eneste andre prosjekt-RPC — ingen vakt i kroppen.
--
-- Demonstrert av en angriper: en innlogget bruker UTEN medlemskap i noe
-- prosjekt kunne lese statusen på en hvilken som helst bestilling, bruke
-- feilmeldingen som orakel på om en ordre-id finnes, og — fordi funksjonen
-- kjører som eier og går utenom RLS — flytte et fremmed prosjekts bestilling
-- fra 'bestilt' til 'mottatt'.
--
-- Funksjonen blir bare kalt internt, med `perform`, fra project_mark_ordered og
-- project_submit_receipt. Begge er SECURITY DEFINER og kjører som eier, som har
-- kjøreretten uansett. Den skal aldri ha vært kallbar utenfra.
--
-- Samme klasse tabbe som pipe_import_costs var i august: en definer-funksjon
-- som gikk under radaren da vaktene ble satt.

revoke execute on function public.project_recompute_status(uuid) from public, anon, authenticated;


-- ── 5. Sekvensene lakk forretningsvolum til alle innloggede ──
--
-- Herdingen i 20260903090200 stengte bare anon, med begrunnelsen at «select på
-- en sekvens røper hvor mange ordrer bedriften har hatt». Nøyaktig den samme
-- lekkasjen sto åpen for `authenticated` — som i denne modellen inkluderer
-- byggeplassbrukerne hele prosjekt-tilgangsmodellen ble bygd for å gjerde inne.
--
-- `usage` blir stående: kontoret setter inn direkte i projects og
-- project_orders, og trenger nextval. Hull i serien er uansett uttrykkelig
-- greit ifølge init-migrasjonen — det er `select last_value` som er problemet.

revoke select on sequence public.projects_project_number_seq         from authenticated;
revoke select on sequence public.project_orders_order_number_seq     from authenticated;
revoke select on sequence public.project_receipts_receipt_number_seq from authenticated;
revoke select on sequence public.pipe_orders_order_number_seq        from authenticated;
revoke select on sequence public.pipe_invoices_invoice_number_seq    from authenticated;


-- ── 6. Fakturabeløpet regnes i basen ──
--
-- `pipe_create_invoice` lagret `p_total` slik den kom inn fra nettleseren, og
-- sammenlignet den aldri med bestillingene den knyttet til.
--
-- Kontrasten er skarp: hele uttaksdelen henter prisene fra basen NETTOPP for at
-- klienten ikke skal bestemme dem — «En kunde som endrer prisen i nettleseren
-- endrer ingenting», står det i init-migrasjonen. Men beløpet Hauge Maskin
-- faktisk fakturerer ble regnet ut i en utestet useMemo og lagret ordrett.
--
-- Konkret hva det kostet: linjer uten pris utelates fra summen i grensesnittet.
-- En katalogvare som har mistet prisen sin reduserte altså stille det som ble
-- fakturert, og ingen kunne se det.
--
-- Krever kontortilgang, så det er ikke et hull utad. Men det er ett tall som
-- ikke stemmer med et annet, og det er tallet som går til kunden.
--
-- I tillegg: en ukjent ordre-id ble ikke avvist. Et grunnlag på bestillinger
-- som ikke finnes ble opprettet, tomt, med beløpet klienten oppga.

CREATE OR REPLACE FUNCTION public.pipe_create_invoice(
  p_customer_name text,
  p_period_from date,
  p_period_to date,
  p_order_ids uuid[],
  p_total numeric,
  p_note text DEFAULT NULL::text
)
 RETURNS pipe_invoices
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_invoice public.pipe_invoices;
  v_already int;
  v_finnes int;
  v_sum numeric;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_order_ids is null or array_length(p_order_ids, 1) is null then
    raise exception 'Ingen bestillinger valgt';
  end if;
  if p_period_from is null or p_period_to is null then
    raise exception 'Både fra- og til-dato må fylles ut';
  end if;

  -- Alle id-ene må peke på noe. Ellers blir grunnlaget tomt uten å si fra.
  select count(*) into v_finnes from public.pipe_orders where id = any(p_order_ids);
  if v_finnes <> array_length(p_order_ids, 1) then
    raise exception 'Fant ikke alle bestillingene. Last siden på nytt.';
  end if;

  -- Ei bestilling skal aldri hamne på to grunnlag. Sjekken ligg her og ikkje
  -- berre i grensesnittet, i tilfelle to faner blir brukte samtidig.
  select count(*) into v_already
  from public.pipe_orders
  where id = any(p_order_ids) and invoice_id is not null;

  if v_already > 0 then
    raise exception '% av bestillingene er allerede fakturert', v_already;
  end if;

  -- Beløpet kommer HERFRA, ikke fra klienten. p_total blir stående i
  -- signaturen så eldre klienter ikke feiler, men verdien blir ikke brukt.
  select coalesce(sum(total), 0) into v_sum
    from public.pipe_orders where id = any(p_order_ids);

  insert into public.pipe_invoices (customer_name, period_from, period_to, total, note)
  values (p_customer_name, p_period_from, p_period_to, v_sum, p_note)
  returning * into v_invoice;

  update public.pipe_orders
  set invoice_id = v_invoice.id
  where id = any(p_order_ids);

  return v_invoice;
end;
$function$;


-- ── 5. Storage-policyene: trygg cast, og opprydding som virker ──
--
-- TO FEIL:
--
-- (a) `((storage.foldername(name))[1])::uuid` KASTER på et navn der første ledd
--     ikke er en uuid. Ligger det først én slik rad i bøtta — lagt inn av
--     service_role, eller av en mappe laget fra Supabase-dashbordet, som får en
--     `.emptyFolderPlaceholder` — så feiler HVER select mot storage.objects som
--     rører den raden, for alle innloggede. Da stopper miniatyrer, signerte
--     lenker og bildene i PDF-en for alle prosjekter samtidig.
--
--     Regexen foran casten gjør at en slik rad bare ikke matcher, i stedet for
--     å velte spørringen.
--
-- (b) Sletting var kontorets alene. Det er riktig for dokumentasjon som er
--     kvittert for — plassen skal ikke kunne fjerne bevis i ettertid. Men det
--     gjaldt også bildene han nettopp lastet opp og ikke har kvittert for ennå:
--     trykket han på søppelbøtta, forsvant miniatyren fra skjermen mens fila
--     ble liggende. Han trodde den var borte. Den lå der, lesbar for alle på
--     prosjektet.
--
--     Nå kan et prosjektmedlem slette en fil under sitt eget prosjekt SÅ LENGE
--     ingen kvittering peker på den. I det mottaket er registrert, er den
--     kontorets.

do $$
begin
  drop policy if exists "mottaksbilde les" on storage.objects;
  create policy "mottaksbilde les" on storage.objects
    for select to authenticated
    using (
      bucket_id = 'mottak-bilder'
      -- Uuid-FORMEN, ikke bare 36 tegn fra riktig alfabet. «000…0» (36 nuller)
      -- og 36 bindestreker matchet den forrige regexen, kastet på casten, og
      -- ville fått hver select mot bøtta til å feile for alle innloggede.
      and name ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
      and public.hm_er_prosjektmedlem(((storage.foldername(name))[1])::uuid)
    );

  drop policy if exists "mottaksbilde skriv" on storage.objects;
  create policy "mottaksbilde skriv" on storage.objects
    for insert to authenticated
    with check (
      bucket_id = 'mottak-bilder'
      and name ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'
      and public.hm_er_prosjektmedlem(((storage.foldername(name))[1])::uuid)
    );

  drop policy if exists "mottaksbilde slett" on storage.objects;
  create policy "mottaksbilde slett" on storage.objects
    for delete to authenticated
    using (
      bucket_id = 'mottak-bilder'
      and (
        public.hm_er_kontor()
        or (
          name ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
          and public.hm_er_prosjektmedlem(((storage.foldername(name))[1])::uuid)
          /*
           * SITT EGET bilde, ikke hvem som helst sitt på prosjektet.
           *
           * Uten eiersjekken kunne Per slette Karis uferdige opplasting. Og
           * siden RPC-en nå krever at fila finnes, ville hennes kvittering
           * feilet med «Fant ikke bildet» — en annens sletting blokkerte
           * altså hennes mottak. Før eksistenskravet var følgen bare at fila
           * ble liggende; nå er den verre.
           */
          and owner = auth.uid()
          -- Bare det som ennå ikke er dokumentasjon
          and not exists (
            select 1 from public.project_receipt_photos ph where ph.path = storage.objects.name
          )
        )
      )
    );

exception when insufficient_privilege or wrong_object_type then
  raise warning 'Fikk ikke oppdatert policyene på storage.objects (%). Se README under «Bilde i mottakskontrollen».', sqlerrm;
end $$;

-- ══════════════════════════════════════════════════════════════════════
-- 20260903094000_authenticated_utan_truncate.sql
-- ══════════════════════════════════════════════════════════════════════

-- Tredje runde: det Supabase gir bort til «authenticated», og tal som ikkje er tal.
--
-- BAKGRUNN
--
-- Supabase køyrer `alter default privileges in schema public grant all on
-- tables to anon, authenticated`. «all» er ikkje select/insert/update/delete –
-- det er òg TRUNCATE, REFERENCES, TRIGGER og MAINTAIN.
--
-- Migrasjonane hittil har trekt dette tilbake frå anon, og resonnementet står
-- skrive i dei: «RLS stoppar dei tre første, men RLS dekkjer ikkje TRUNCATE».
-- Det er rett. Det stoppa berre eitt steg for tidleg: authenticated fekk behalde
-- heile settet, og authenticated er i denne modellen kven som helst som har
-- registrert seg – sjølvregistrering er open, og ein konto utan rad i
-- system_users har ingen tilgang, men han ER authenticated.
--
--   truncate public.system_users cascade;   -- heile tilgangsmodellen borte
--   truncate public.pipe_types cascade;     -- heile katalogen borte
--   select setval('public.projects_project_number_seq', 9999);
--
-- RLS ser ingen av dei: TRUNCATE går utanom policyar, og setval krev UPDATE på
-- sekvensen, ikkje SELECT – og det var berre SELECT som blei trekt.
--
-- PostgREST sender aldri TRUNCATE eller setval, så dette er ein liggjande
-- rettigheit og ikkje ein open veg inn. Det er likevel presis den rettigheita
-- ingen har bruk for, og ho kostar ingenting å ta bort.

-- ═══════════════════════════════════════════════════════════════════
--  Tabellane: berre dei fire rettigheitene appen faktisk brukar
-- ═══════════════════════════════════════════════════════════════════
--
-- RLS avgjer framleis kva rader kvar av dei når. Dette avgjer berre kva
-- verb som finst.

do $$
declare
  t text;
begin
  foreach t in array array[
    'pipe_categories', 'pipe_types', 'pipe_settings', 'pipe_orders',
    'pipe_order_lines', 'pipe_invoices', 'pipe_stock_log',
    'system_users', 'super_admins',
    'projects', 'project_members', 'project_orders', 'project_order_lines',
    'project_receipts', 'project_receipt_lines', 'project_receipt_photos'
  ]
  loop
    execute format('revoke all on public.%I from authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- ═══════════════════════════════════════════════════════════════════
--  Sekvensane: UPDATE er setval
-- ═══════════════════════════════════════════════════════════════════
--
-- SELECT blei trekt i førre runde fordi eit nummer fortel kor mange
-- bestillingar huset har. UPDATE er verre: med han kan kven som helst innlogga
-- skru nummerserien framover, eller bakover så to bestillingar får same nummer.
-- USAGE blir ståande – nextval er det kontoret treng når det legg inn direkte.

do $$
declare
  s text;
begin
  foreach s in array array[
    'projects_project_number_seq',
    'project_orders_order_number_seq',
    'project_receipts_receipt_number_seq',
    'pipe_orders_order_number_seq',
    'pipe_invoices_invoice_number_seq'
  ]
  loop
    if to_regclass('public.' || s) is not null then
      execute format('revoke update on sequence public.%I from public, anon, authenticated', s);
    end if;
  end loop;
end $$;

-- ═══════════════════════════════════════════════════════════════════
--  Dei to funksjonane ingen hadde trekt
-- ═══════════════════════════════════════════════════════════════════
--
-- Ingen av dei er SECURITY DEFINER, og ingen av dei gjer noko: triggeren
-- nektar å bli kalla direkte, og slugifyen er ein rein strengfunksjon. Dei blir
-- trekte fordi ei oppteljing som ikkje går heilt opp, sluttar å bli lesen.

revoke all on function public.pipe_touch_updated_at() from public, anon;
revoke all on function public.pipe_slugify(text) from public, anon;

-- ═══════════════════════════════════════════════════════════════════
--  NaN er ikkje eit antal
-- ═══════════════════════════════════════════════════════════════════
--
-- Postgres sorterer NaN som det STØRSTE numeriske talet. Difor er «NaN <= 0»
-- usant, «NaN > 0» sant, og både vakta i funksjonane og CHECK-en på kolonnen
-- slepp han gjennom. Verre: statusutrekninga spør «mottatt < bestilt», og
-- NaN < 10 er usant – så ei bestilling der det kom «NaN» av ei vare, står som
-- fullt mottatt.
--
-- Infinity er same historia. Begge kjem inn som JSON-strengar, som numeric
-- godtek: '{"received_qty":"NaN"}'.

alter table public.project_order_lines
  drop constraint if exists project_order_lines_requested_qty_check;
alter table public.project_order_lines
  add constraint project_order_lines_requested_qty_check
  check (requested_qty > 0 and requested_qty < 'Infinity'::numeric);

alter table public.project_order_lines
  drop constraint if exists project_order_lines_ordered_qty_check;
alter table public.project_order_lines
  add constraint project_order_lines_ordered_qty_check
  check (ordered_qty is null or (ordered_qty >= 0 and ordered_qty < 'Infinity'::numeric));

alter table public.project_receipt_lines
  drop constraint if exists project_receipt_lines_received_qty_check;
alter table public.project_receipt_lines
  add constraint project_receipt_lines_received_qty_check
  check (received_qty >= 0 and received_qty < 'Infinity'::numeric);

-- ═══════════════════════════════════════════════════════════════════
--  project_recompute_status: vakta inn i kroppen
-- ═══════════════════════════════════════════════════════════════════
--
-- Funksjonen er SECURITY DEFINER og har ingen vakt i det heile – det einaste
-- som held han stengd, er «revoke execute» frå førre runde. Det held i dag, og
-- «create or replace» tek vare på rettigheitene. Men ein «drop» + «create» i ein
-- seinare migrasjon ville stille gitt han tilbake til anon og authenticated,
-- gjennom nettopp dei default privileges denne fila handlar om.
--
-- Ei linje i kroppen overlever det.

create or replace function public.project_recompute_status(p_order_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
  v_prosjekt uuid;
  v_bestilte integer;
  v_uferdige integer;
  v_motteke integer;
begin
  select status, project_id into v_status, v_prosjekt
    from public.project_orders where id = p_order_id;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  -- ── DET EINASTE SOM ER NYTT I DENNE FUNKSJONEN ──
  -- Kontoret, eller nokon som høyrer prosjektet til: same krins som resten av
  -- skrivevegane inn på ei bestilling. Same melding som dei andre, så han ikkje
  -- fortel skilnaden på «finst ikkje» og «ikkje din».
  if not public.hm_er_kontor()
     and not exists (
       select 1 from public.project_members m
        where m.project_id = v_prosjekt
          and m.email = lower(coalesce(auth.jwt() ->> 'email', ''))
     )
  then
    raise exception 'Fant ikke bestillingen';
  end if;

  -- 'meldt' og 'avvist' ligg før leveransen og skal ikkje rørast her
  if v_status in ('meldt', 'avvist') then
    return v_status;
  end if;

  select count(*) into v_bestilte
    from public.project_order_lines
   where order_id = p_order_id and coalesce(ordered_qty, 0) > 0;

  if v_bestilte = 0 then
    return v_status;
  end if;

  select
    count(*) filter (where mottatt < l.ordered_qty),
    count(*) filter (where mottatt > 0)
    into v_uferdige, v_motteke
  from public.project_order_lines l
  cross join lateral (
    select coalesce(sum(rl.received_qty), 0) as mottatt
      from public.project_receipt_lines rl
      join public.project_receipts r on r.id = rl.receipt_id
     where rl.order_line_id = l.id and r.order_id = p_order_id
  ) s
  where l.order_id = p_order_id and coalesce(l.ordered_qty, 0) > 0;

  v_status := case
    when v_uferdige = 0 then 'mottatt'
    when v_motteke > 0 then 'delvis'
    else 'bestilt'
  end;

  update public.project_orders set status = v_status where id = p_order_id;
  return v_status;
end;
$$;

revoke all on function public.project_recompute_status(uuid) from public, anon, authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260903095000_avvik_handtert.sql
-- ══════════════════════════════════════════════════════════════════════

-- Eit avvik skal kunne lukkast.
--
-- Avvika kom fram: plassen registrerer «skadet» eller «feil vare», og kontoret
-- ser det under Å bestille → Avvik. Men lista hadde ingen botn. Ingen dato,
-- ingen filter, ingen måte å seie «denne er ordna». Ho voks berre.
--
-- Etter ein sesong er ho historikk med reklamasjonar frå i fjor øvst i
-- synsfeltet, og då sluttar ho å bli lesen. Ei liste ingen les er funksjonelt
-- det same som eit avvik som aldri kom fram – berre med eit skjermbilde som ser
-- ut som om det verkar.

alter table public.project_receipt_lines
  add column if not exists resolved_at timestamptz,
  add column if not exists resolved_by text;

-- Uhandsama avvik først. Indeksen er delvis: dei handsama er dei mange, og det
-- er dei uhandsama spørjinga alltid leitar etter.
create index if not exists idx_receipt_lines_uhandsama
  on public.project_receipt_lines (receipt_id)
  where deviation <> 'ingen' and resolved_at is null;

/*
 * Kontoret krysser av.
 *
 * Går gjennom ein funksjon og ikkje rett på tabellen, av same grunn som resten
 * av skrivevegane: policyen på project_receipt_lines slepp plassen til for at
 * han skal få skrive mottaket sitt, og han skal ikkje kunne lukke sitt eige
 * avvik. Det er kontoret som følgjer det opp mot leverandøren.
 */
create or replace function public.project_resolve_deviation(
  p_line_id uuid,
  p_handtert boolean default true
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_avvik text;
begin
  if not public.hm_er_kontor() then
    raise exception 'Bare kontoret kan håndtere avvik';
  end if;

  select deviation into v_avvik from public.project_receipt_lines where id = p_line_id;
  if not found then
    raise exception 'Fant ikke avviket';
  end if;
  if v_avvik = 'ingen' then
    raise exception 'Denne linjen har ikke noe avvik';
  end if;

  update public.project_receipt_lines
     set resolved_at = case when p_handtert then now() else null end,
         resolved_by = case when p_handtert then nullif(auth.jwt() ->> 'email', '') else null end
   where id = p_line_id;
end;
$$;

revoke all on function public.project_resolve_deviation(uuid, boolean) from public, anon;
grant execute on function public.project_resolve_deviation(uuid, boolean) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260924100000_bestilling_grunnlag.sql
-- ══════════════════════════════════════════════════════════════════════

-- Bestilling for henting: grunnlaget.
--
-- Ei bestilling er eit uttak meldt på førehand. Ho blir ei rad i pipe_orders
-- med kind = 'bestilling', og skil seg frå eit uttak berre i NÅR lageret blir
-- trekt: ved godkjenning, ikkje ved innsending. Heile resonnementet står i
-- docs/superpowers/specs/2026-09-24-bestilling-for-henting-design.md.
--
-- Fila kan køyrast om att på ein base som er i bruk. omkoyring.test.mjs prøver
-- nettopp det, og kvar setning her er skriven for å tole det.


-- ── 1. Nye kolonner på pipe_orders ──

alter table public.pipe_orders
  add column if not exists kind text not null default 'uttak',
  add column if not exists stock_drawn_at timestamptz,
  add column if not exists pickup_date date,
  add column if not exists pickup_now boolean not null default false,
  add column if not exists customer_type text,
  add column if not exists org_number text,
  add column if not exists billing_address text,
  add column if not exists customer_message text;

/*
 * REKKJEFØLGJA ER MED VILJE.
 *
 * stock_drawn_at kom til utan standard, og kvart uttak som finst får
 * tidspunktet det blei sendt inn – det var då lageret blei trekt. Først
 * DERETTER blir standarden now(). Stod standarden der frå starten, ville kvart
 * gamle uttak fått tidspunktet migrasjonen køyrde.
 *
 * Berre uttak blir fylte. Ei bestilling som ventar skal ha null: det er nettopp
 * det som seier at lageret ikkje er trekt. Ved omkøyring finst det ingen uttak
 * utan tidspunkt, så setninga rører då ingenting.
 */
update public.pipe_orders
   set stock_drawn_at = created_at
 where kind = 'uttak' and stock_drawn_at is null;

alter table public.pipe_orders alter column stock_drawn_at set default now();

alter table public.pipe_orders drop constraint if exists pipe_orders_kind_check;
alter table public.pipe_orders add constraint pipe_orders_kind_check
  check (kind in ('uttak', 'bestilling'));

alter table public.pipe_orders drop constraint if exists pipe_orders_customer_type_check;
alter table public.pipe_orders add constraint pipe_orders_customer_type_check
  check (customer_type is null or customer_type in ('privat', 'bedrift'));

/*
 * REGELEN OM LAGER OG STATUS.
 *
 * For ei bestilling seier statusen alltid om lageret er trekt: «ny» og
 * «avvist» betyr ikkje trekt, «behandlet» og «levert» betyr trekt.
 *
 * Utan denne kunne ein vanleg `update ... set status = 'behandlet'` –
 * statusveljaren i adminpanelet, eller «Merk som behandlet» på fleire rader –
 * gjort ei bestilling «klar til henting» utan at eit einaste rør var trekt.
 * Med han er godkjenningsfunksjonen den einaste vegen frå «ny» til «behandlet».
 */
alter table public.pipe_orders drop constraint if exists pipe_orders_bestilling_lager;
alter table public.pipe_orders add constraint pipe_orders_bestilling_lager check (
  kind <> 'bestilling'
  or (status in ('ny', 'avvist') and stock_drawn_at is null)
  or (status in ('behandlet', 'levert') and stock_drawn_at is not null)
);

-- Det kontoret og e-posten treng for å gjere jobben sin.
alter table public.pipe_orders drop constraint if exists pipe_orders_bestilling_felt;
alter table public.pipe_orders add constraint pipe_orders_bestilling_felt check (
  kind <> 'bestilling'
  or (customer_type is not null and pickup_date is not null and customer_email is not null)
);

-- Stripa «Venter på godkjenning» spør etter nettopp dette, kvart minutt.
create index if not exists idx_pipe_orders_kind_status on public.pipe_orders (kind, status);


-- ── 2. Innstillingane ──

alter table public.pipe_settings
  add column if not exists accept_orders boolean not null default false,
  add column if not exists order_email text,
  add column if not exists payment_terms_days integer not null default 14;

alter table public.pipe_settings drop constraint if exists pipe_settings_payment_terms_check;
alter table public.pipe_settings add constraint pipe_settings_payment_terms_check
  check (payment_terms_days between 0 and 90);

/*
 * BRYTAREN KAN IKKJE SLÅAST PÅ FØR SELJAREN FINST.
 *
 * Vilkåra kunden godtek, og angreskjemaet kunden skal kunne sende, må seie kven
 * som sel og kvar ei angremelding skal. Utan firmanamn, org.nr., adresse og
 * e-post er begge ugyldige – og eit skjema som tek imot bestillingar frå
 * privatpersonar utan dei, bryt angrerettlova frå første bestilling.
 */
alter table public.pipe_settings drop constraint if exists pipe_settings_accept_orders_check;
alter table public.pipe_settings add constraint pipe_settings_accept_orders_check check (
  not accept_orders
  or (
    nullif(btrim(company_name), '') is not null
    and nullif(btrim(coalesce(org_number, '')), '') is not null
    and nullif(btrim(coalesce(address, '')), '') is not null
    and nullif(btrim(coalesce(email, '')), '') is not null
  )
);

/*
 * EIGA VISNING, IKKJE NYE KOLONNER PÅ pipe_public_settings.
 *
 * `create or replace view` kan leggje til kolonner bakerst, men aldri fjerne
 * nokon. Ved omkøyring av supabase-setup.sql køyrer 20260903090200 først og
 * lagar pipe_public_settings med sine kolonner – mot ei visning som då ville
 * hatt to fleire. Postgres nektar («cannot drop columns from view»), og heile
 * fila stoppar på ein base som er i bruk. Ei eiga visning har ingen eldre
 * definisjon å kollidere med.
 *
 * order_email er ikkje med: varseladressa er kontoret sin.
 */
create or replace view public.pipe_public_order_settings as
  select id, accept_orders, payment_terms_days
    from public.pipe_settings;

comment on view public.pipe_public_order_settings is
  'Det bestillingsskjemaet treng å vite: om det er ope, og betalingsfristen. Varseladressa er ikkje med.';

-- REVOKE FØR GRANT, same grunn som i 20260903090200: Supabase deler ut alt på
-- nye visningar til anon, og ei visning utan security_invoker skriv rett
-- gjennom til tabellen bak.
revoke all on public.pipe_public_order_settings from public, anon, authenticated;
grant select on public.pipe_public_order_settings to anon, authenticated;


-- ── 3. E-postloggen ──
--
-- Éi rad per e-post som er send, eller som er i ferd med å bli send. Den unike
-- nøkkelen på (bestilling, type) er låsen som hindrar at same e-post går to
-- gonger – sjå pipe_email_claim i 20260924100200.

create table if not exists public.pipe_order_emails (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.pipe_orders(id) on delete cascade,
  type text not null check (type in ('kvittering', 'kontor', 'klar', 'avvist')),
  recipient text not null,
  claimed_at timestamptz not null default now(),
  sent_at timestamptz,
  provider_id text,
  unique (order_id, type)
);

create index if not exists idx_pipe_order_emails_claimed on public.pipe_order_emails (claimed_at desc);
create index if not exists idx_pipe_order_emails_recipient on public.pipe_order_emails (recipient, claimed_at desc);

alter table public.pipe_order_emails enable row level security;

drop policy if exists "pipe_order_emails les" on public.pipe_order_emails;
create policy "pipe_order_emails les" on public.pipe_order_emails
  for select to authenticated using (public.hm_er_kontor());

-- Kontoret les loggen på bestillingskortet. Ingen skriv i han utanom
-- funksjonane, som køyrer med eigaren sine rettar.
revoke all on public.pipe_order_emails from public, anon, authenticated;
grant select on public.pipe_order_emails to authenticated;


-- ── 4. Sletting: berre det som faktisk blei teke ut, går tilbake ──
--
-- Fram til no hadde kvar ordre trekt lageret i det ho blei sendt inn, så
-- sletting la alltid røra tilbake. Ei bestilling som aldri blei godkjend, har
-- aldri teke noko – og å leggje tilbake røra hennar ville lagt til rør som
-- aldri var borte.

create or replace function public.pipe_delete_order(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line record;
  v_balance numeric;
  v_number bigint;
  v_drawn timestamptz;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  -- Låsen: ei godkjenning eller avvising av same bestilling ventar til slettinga
  -- er ferdig, og omvendt – elles kunne lageret bli lagt tilbake to gonger, eller
  -- aldri.
  select order_number, stock_drawn_at into v_number, v_drawn
    from public.pipe_orders where id = p_order_id
     for update;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;

  if v_drawn is not null then
    for v_line in
      select pipe_type_id, name, quantity from public.pipe_order_lines where order_id = p_order_id
    loop
      if v_line.pipe_type_id is not null then
        update public.pipe_types set stock = stock + v_line.quantity
          where id = v_line.pipe_type_id
          returning stock into v_balance;

        insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note, created_by)
        values (v_line.pipe_type_id, v_line.name, v_line.quantity, v_balance, 'sletting',
                'Slettet bestilling #' || v_number, auth.uid());
      end if;
    end loop;
  end if;

  delete from public.pipe_orders where id = p_order_id;
end;
$$;

revoke all on function public.pipe_delete_order(uuid) from public, anon;
grant execute on function public.pipe_delete_order(uuid) to authenticated;


-- ── 5. Fakturagrunnlaget tek berre det som har forlate lageret ──
--
-- Ei bestilling som ventar, eller som er avvist, har ingen rør på seg å
-- fakturere. Resten av kroppen er som i 20260903093000, pluss radlåsen.

create or replace function public.pipe_create_invoice(
  p_customer_name text,
  p_period_from date,
  p_period_to date,
  p_order_ids uuid[],
  p_total numeric,
  p_note text default null
)
returns public.pipe_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invoice public.pipe_invoices;
  v_already int;
  v_finnes int;
  v_ikkje_trekt int;
  v_sum numeric;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_order_ids is null or array_length(p_order_ids, 1) is null then
    raise exception 'Ingen bestillinger valgt';
  end if;
  if p_period_from is null or p_period_to is null then
    raise exception 'Både fra- og til-dato må fylles ut';
  end if;

  -- Låsen: ei avvising av ei av bestillingane ventar til fakturaen er laga, og
  -- omvendt. Utan han kunne ei bestilling bli avvist mellom sjekkane under og
  -- oppdateringa nedst, og få faktura likevel. Sortert, så to fakturaer som
  -- deler bestillingar, ikkje kan låse kvarandre fast.
  perform 1 from public.pipe_orders where id = any(p_order_ids) order by id for update;

  select count(*) into v_finnes from public.pipe_orders where id = any(p_order_ids);
  if v_finnes <> array_length(p_order_ids, 1) then
    raise exception 'Fant ikke alle bestillingene. Last siden på nytt.';
  end if;

  select count(*) into v_already
    from public.pipe_orders
   where id = any(p_order_ids) and invoice_id is not null;
  if v_already > 0 then
    raise exception '% av bestillingene er allerede fakturert', v_already;
  end if;

  select count(*) into v_ikkje_trekt
    from public.pipe_orders
   where id = any(p_order_ids) and stock_drawn_at is null;
  if v_ikkje_trekt > 0 then
    raise exception '% av bestillingene er ikke godkjent', v_ikkje_trekt;
  end if;

  select coalesce(sum(total), 0) into v_sum
    from public.pipe_orders where id = any(p_order_ids);

  insert into public.pipe_invoices (customer_name, period_from, period_to, total, note)
  values (p_customer_name, p_period_from, p_period_to, v_sum, p_note)
  returning * into v_invoice;

  update public.pipe_orders
     set invoice_id = v_invoice.id
   where id = any(p_order_ids);

  return v_invoice;
end;
$$;

revoke all on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) from public, anon;
grant execute on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260924100100_bestilling_funksjonar.sql
-- ══════════════════════════════════════════════════════════════════════

-- Bestilling for henting: innsending, oppslag, godkjenning og avvisning.
--
-- Kunden er anonym, så innsendinga går gjennom ein funksjon og ikkje eit
-- INSERT – same grunn som pipe_submit_order: prisane skal hentast i basen, og
-- ingenting klienten meiner om pris, namn eller hentedag skal takast for god
-- fisk. Kontoret godkjenner og avviser gjennom funksjonar fordi begge flyttar
-- rør, og det må skje i same transaksjon som statusen.


-- ── Organisasjonsnummer ──

/*
 * Modulus 11 med vektene 3 2 7 6 5 4 3 2. Norske organisasjonsnummer har ni
 * siffer og startar på 8 eller 9. Rest 0 gir kontrollsiffer 0; kontrollsiffer
 * 10 finst ikkje, så eit nummer som ville trengt det er ugyldig.
 *
 * Same regel som supabase/functions/_shared/orgnr.ts. Skjemaet seier frå med
 * ein gong, men det er denne som avgjer.
 */
create or replace function public.hm_orgnr_gyldig(p_orgnr text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  v text := regexp_replace(coalesce(p_orgnr, ''), '\s', '', 'g');
  v_vekter int[] := array[3, 2, 7, 6, 5, 4, 3, 2];
  v_sum int := 0;
  v_rest int;
  v_kontroll int;
begin
  if v !~ '^[89][0-9]{8}$' then
    return false;
  end if;
  for i in 1..8 loop
    v_sum := v_sum + substr(v, i, 1)::int * v_vekter[i];
  end loop;
  v_rest := v_sum % 11;
  v_kontroll := case when v_rest = 0 then 0 else 11 - v_rest end;
  return v_kontroll <> 10 and v_kontroll = substr(v, 9, 1)::int;
end;
$$;

-- Treng inga kjørerett: han blir berre kalla inne frå pipe_submit_pickup_order,
-- som køyrer med eigaren sine rettar.
revoke all on function public.hm_orgnr_gyldig(text) from public, anon, authenticated;


-- ── Innsending ──

create or replace function public.pipe_submit_pickup_order(
  p_customer_type text,
  p_customer_name text,
  p_customer_email text,
  p_lines jsonb,
  p_customer_phone text default null,
  p_company text default null,
  p_org_number text default null,
  p_billing_address text default null,
  p_pickup_now boolean default false,
  p_pickup_date date default null,
  p_comment text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_settings public.pipe_settings;
  v_type text := lower(btrim(coalesce(p_customer_type, '')));
  v_name text := nullif(btrim(coalesce(p_customer_name, '')), '');
  v_email text := lower(nullif(btrim(coalesce(p_customer_email, '')), ''));
  v_phone text := nullif(btrim(coalesce(p_customer_phone, '')), '');
  v_company text := nullif(btrim(coalesce(p_company, '')), '');
  v_org text := nullif(regexp_replace(coalesce(p_org_number, ''), '\s', '', 'g'), '');
  v_address text := nullif(btrim(coalesce(p_billing_address, '')), '');
  v_comment text := nullif(btrim(coalesce(p_comment, '')), '');
  v_now boolean := coalesce(p_pickup_now, false);
  -- Norsk dato, ikkje UTC: mellom midnatt og klokka to om natta er «i dag» i
  -- UTC framleis i går, og då ville ein kunde som bestilte klokka ett fått
  -- beskjed om at dagen hans er tilbake i tid.
  v_today date := (now() at time zone 'Europe/Oslo')::date;
  v_pickup date;
  v_order public.pipe_orders;
  v_line jsonb;
  v_pipe public.pipe_types;
  v_qty numeric;
  v_total numeric := 0;
  v_i integer := 0;
begin
  select * into v_settings from public.pipe_settings where id = 1;
  if not coalesce(v_settings.accept_orders, false) then
    raise exception 'Vi tar ikke imot bestillinger på nett akkurat nå';
  end if;

  if v_type not in ('privat', 'bedrift') then
    raise exception 'Velg om du bestiller som privatperson eller bedrift';
  end if;

  if v_name is null then
    raise exception 'Navn må fylles ut';
  end if;
  if length(v_name) > 100 then
    raise exception 'Navnet er for langt (høyst 100 tegn)';
  end if;

  if v_email is null then
    raise exception 'E-post må fylles ut';
  end if;
  -- Same mønster som i supabase/functions/_shared/epostadresse.ts, der det står
  -- kvifor det er strengt. Endrar du det eine, endrar du det andre.
  if length(v_email) > 254
     or v_email !~ '^[A-Za-z0-9_+-]+(\.[A-Za-z0-9_+-]+)*@[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*\.[A-Za-z]{2,}$' then
    raise exception 'E-postadressen ser ikke riktig ut';
  end if;

  if v_phone is null and coalesce(v_settings.require_phone, true) then
    raise exception 'Telefonnummer må fylles ut';
  end if;
  if length(coalesce(v_phone, '')) > 30 then
    raise exception 'Telefonnummeret er for langt';
  end if;

  if v_type = 'bedrift' then
    if v_company is null then
      raise exception 'Firmanavn må fylles ut';
    end if;
    if length(v_company) > 120 then
      raise exception 'Firmanavnet er for langt (høyst 120 tegn)';
    end if;
    if not public.hm_orgnr_gyldig(v_org) then
      raise exception 'Organisasjonsnummeret er ikke gyldig';
    end if;
    -- Ein bedrift blir fakturert på org.nr. Ei adresse som følgde med frå
    -- skjemaet, blir ikkje lagra: ingen har bede om henne.
    v_address := null;
  else
    if v_address is null then
      raise exception 'Fakturaadresse må fylles ut';
    end if;
    if length(v_address) > 200 then
      raise exception 'Adressen er for lang (høyst 200 tegn)';
    end if;
    v_company := null;
    v_org := null;
  end if;

  if length(coalesce(v_comment, '')) > 1000 then
    raise exception 'Kommentaren er for lang (høyst 1000 tegn)';
  end if;

  if v_now then
    v_pickup := v_today;
  else
    v_pickup := p_pickup_date;
    if v_pickup is null then
      raise exception 'Velg hvilken dag du vil hente';
    end if;
    if v_pickup < v_today then
      raise exception 'Hentedagen kan ikke være tilbake i tid';
    end if;
    if v_pickup > v_today + 90 then
      raise exception 'Hentedagen kan være høyst 90 dager fram';
    end if;
  end if;

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Bestillingen er tom';
  end if;
  if jsonb_array_length(p_lines) > 100 then
    raise exception 'For mange varelinjer';
  end if;

  /*
   * TAKA.
   *
   * Skjemaet er ope for alle, og kvar bestilling sender ein kvittering til
   * adressa som står i henne. Utan tak kunne kven som helst fylt innboksen til
   * ein framand med kvitteringar frå Hauge Maskin, eller fylt lista til kontoret
   * med falske bestillingar. Ingen av dei trekkjer lageret – det gjer berre
   * godkjenninga – men begge kostar.
   *
   * LÅSEN. Begge taka er ei teljing følgt av ein insert, utan noko som bind dei
   * saman. Under READ COMMITTED kan fleire samtidige kall alle telje under
   * grensa før nokon av dei har sett inn rada si, og alle slepp gjennom – eit
   * skript kunne då sendt langt fleire enn fem eller tretti. Låsen gjer
   * innsendingane serielle: det neste kallet ventar til det førre er ferdig, og
   * tel då rada det nettopp sette inn. Éin global nøkkel er nok – innsending
   * skjer sjeldan, og begge taka skal vere eksakte. Transaksjonsomfanget
   * (xact) sleppar låsen automatisk når funksjonen er ferdig, anten ho lykkast
   * eller feilar.
   */
  perform pg_advisory_xact_lock(hashtext('pipe_submit_pickup_order'));

  if (select count(*) from public.pipe_orders
       where kind = 'bestilling' and customer_email = v_email
         and created_at > now() - interval '24 hours') >= 5 then
    raise exception 'Du har sendt mange bestillinger det siste døgnet. Ring oss, så hjelper vi deg.';
  end if;
  if (select count(*) from public.pipe_orders
       where kind = 'bestilling' and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Vi tar imot veldig mange bestillinger akkurat nå. Prøv igjen om litt.';
  end if;

  insert into public.pipe_orders (
    kind, status, stock_drawn_at, customer_type, customer_name, customer_email, customer_phone,
    company, org_number, billing_address, pickup_date, pickup_now, comment
  ) values (
    'bestilling', 'ny', null, v_type, v_name, v_email, v_phone,
    v_company, v_org, v_address, v_pickup, v_now, v_comment
  )
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    -- Sjekka før castane, så ei oppdikta id eller ein tekst i mengdefeltet gir
    -- ei norsk melding og ikkje ein Postgres-feil på engelsk.
    if coalesce(v_line ->> 'pipe_type_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Ukjent vare i bestillingen';
    end if;
    if coalesce(v_line ->> 'quantity', '') !~ '^[0-9]+(\.[0-9]+)?$' then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;

    v_qty := round((v_line ->> 'quantity')::numeric, 2);
    if v_qty <= 0 then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;
    if v_qty > 100000 then
      raise exception 'Mengden er urimelig stor';
    end if;

    select * into v_pipe from public.pipe_types where id = (v_line ->> 'pipe_type_id')::uuid;
    if not found then
      raise exception 'Ukjent vare i bestillingen';
    end if;
    if not v_pipe.active then
      raise exception 'Varen % er ikke tilgjengelig', v_pipe.name;
    end if;
    -- Ein privatperson skal sjå totalprisen før bestillinga blir send. Ei vare
    -- utan pris kan difor ikkje bestillast på nett.
    if v_pipe.price is null then
      raise exception 'Varen % kan ikke bestilles på nett. Ring oss for pris.', v_pipe.name;
    end if;

    v_i := v_i + 1;
    insert into public.pipe_order_lines (
      order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order
    ) values (
      v_order.id, v_pipe.id, v_pipe.name, v_pipe.dimension, v_pipe.sku, v_pipe.unit,
      v_qty, v_pipe.price, round(v_pipe.price * v_qty, 2), v_i
    );
    v_total := v_total + round(v_pipe.price * v_qty, 2);
  end loop;

  update public.pipe_orders set total = v_total where id = v_order.id;

  return jsonb_build_object('id', v_order.id, 'order_number', v_order.order_number);
end;
$$;

revoke all on function public.pipe_submit_pickup_order(text, text, text, jsonb, text, text, text, text, boolean, date, text) from public;
grant execute on function public.pipe_submit_pickup_order(text, text, text, jsonb, text, text, text, text, boolean, date, text) to anon, authenticated;


-- ── Kunden slår opp si eiga bestilling ──
--
-- Id-en er ein uuid, ikkje ordrenummeret. Ordrenummera går i rekkjefølgje, og
-- med dei kunne kven som helst bladd gjennom andre sine bestillingar. Lenkja er
-- ein nøkkel: den som har henne, ser bestillinga – det same e-posten ho står i
-- allereie viser. Uttak blir aldri gitt ut denne vegen.

create or replace function public.pipe_get_pickup_order(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', o.id,
    'order_number', o.order_number,
    'created_at', o.created_at,
    'status', o.status,
    'pickup_date', o.pickup_date,
    'pickup_now', o.pickup_now,
    'customer_type', o.customer_type,
    'customer_name', o.customer_name,
    'customer_email', o.customer_email,
    'customer_phone', o.customer_phone,
    'company', o.company,
    'org_number', o.org_number,
    'billing_address', o.billing_address,
    'comment', o.comment,
    'customer_message', o.customer_message,
    'handled_at', o.handled_at,
    'total', o.total,
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', l.name, 'dimension', l.dimension, 'sku', l.sku, 'unit', l.unit,
        'quantity', l.quantity, 'unit_price', l.unit_price, 'line_total', l.line_total
      ) order by l.sort_order)
      from public.pipe_order_lines l
      where l.order_id = o.id
    ), '[]'::jsonb),
    -- Når kunden fekk kvittering, klar og avvist. Kontorets varsel er ikkje
    -- kunden si sak.
    'emails', coalesce((
      select jsonb_object_agg(e.type, e.sent_at)
        from public.pipe_order_emails e
       where e.order_id = o.id and e.sent_at is not null and e.type <> 'kontor'
    ), '{}'::jsonb)
  )
  from public.pipe_orders o
  where o.id = p_id and o.kind = 'bestilling';
$$;

revoke all on function public.pipe_get_pickup_order(uuid) from public;
grant execute on function public.pipe_get_pickup_order(uuid) to anon, authenticated;


-- ── Kontoret godkjenner ──

create or replace function public.pipe_approve_pickup_order(p_id uuid, p_message text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line record;
  v_balance numeric;
  v_message text := nullif(btrim(coalesce(p_message, '')), '');
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if length(coalesce(v_message, '')) > 1000 then
    raise exception 'Meldingen er for lang (høyst 1000 tegn)';
  end if;

  -- Låsen: to faner som godkjenner samtidig, ventar på kvarandre her. Den andre
  -- ser status 'behandlet' og blir avvist, så lageret blir trekt éin gong.
  select * into v_order from public.pipe_orders where id = p_id for update;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;
  if v_order.kind <> 'bestilling' then
    raise exception 'Dette er et uttak, ikke en bestilling';
  end if;
  if v_order.status <> 'ny' then
    raise exception 'Bestillingen er allerede behandlet';
  end if;

  -- Beholdninga får gå i minus, som ved uttak: det er reell informasjon om at
  -- kontoret godkjende meir enn lageret viste.
  for v_line in
    select pipe_type_id, name, quantity from public.pipe_order_lines where order_id = p_id order by sort_order
  loop
    if v_line.pipe_type_id is not null then
      update public.pipe_types set stock = stock - v_line.quantity
        where id = v_line.pipe_type_id
        returning stock into v_balance;

      insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note, created_by)
      values (v_line.pipe_type_id, v_line.name, -v_line.quantity, v_balance, 'bestilling', p_id,
              'Bestilling #' || v_order.order_number || ' godkjent', auth.uid());
    end if;
  end loop;

  -- Status og trekktidspunkt i éi setning. Regelen pipe_orders_bestilling_lager
  -- krev det.
  update public.pipe_orders
     set status = 'behandlet', stock_drawn_at = now(), handled_at = now(),
         handled_by = auth.uid(), customer_message = v_message
   where id = p_id
  returning * into v_order;

  return to_jsonb(v_order);
end;
$$;

revoke all on function public.pipe_approve_pickup_order(uuid, text) from public, anon;
grant execute on function public.pipe_approve_pickup_order(uuid, text) to authenticated;


-- ── Kontoret avviser ──
--
-- Både før og etter godkjenning: ein kunde som aldri kjem, gjer at ei godkjend
-- bestilling må kunne avvisast òg. Var lageret trekt, går røra tilbake.

create or replace function public.pipe_reject_pickup_order(p_id uuid, p_message text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line record;
  v_balance numeric;
  v_message text := nullif(btrim(coalesce(p_message, '')), '');
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if v_message is null then
    raise exception 'Skriv en begrunnelse til kunden';
  end if;
  if length(v_message) > 1000 then
    raise exception 'Meldingen er for lang (høyst 1000 tegn)';
  end if;

  select * into v_order from public.pipe_orders where id = p_id for update;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;
  if v_order.kind <> 'bestilling' then
    raise exception 'Dette er et uttak, ikke en bestilling';
  end if;
  if v_order.status not in ('ny', 'behandlet') then
    raise exception 'Bestillingen kan ikke avvises nå';
  end if;
  if v_order.invoice_id is not null then
    raise exception 'Bestillingen er fakturert. Slett fakturagrunnlaget først.';
  end if;

  if v_order.stock_drawn_at is not null then
    for v_line in
      select pipe_type_id, name, quantity from public.pipe_order_lines where order_id = p_id order by sort_order
    loop
      if v_line.pipe_type_id is not null then
        update public.pipe_types set stock = stock + v_line.quantity
          where id = v_line.pipe_type_id
          returning stock into v_balance;

        insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note, created_by)
        values (v_line.pipe_type_id, v_line.name, v_line.quantity, v_balance, 'avvist', p_id,
                'Avvist bestilling #' || v_order.order_number, auth.uid());
      end if;
    end loop;
  end if;

  update public.pipe_orders
     set status = 'avvist', stock_drawn_at = null, handled_at = now(),
         handled_by = auth.uid(), customer_message = v_message
   where id = p_id
  returning * into v_order;

  return to_jsonb(v_order);
end;
$$;

revoke all on function public.pipe_reject_pickup_order(uuid, text) from public, anon;
grant execute on function public.pipe_reject_pickup_order(uuid, text) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20260924100200_bestilling_epost.sql
-- ══════════════════════════════════════════════════════════════════════

-- Bestilling for henting: e-postlåsen.
--
-- Funksjonen bestilling-epost kan kallast av kven som helst – kunden er ikkje
-- innlogga. Difor tek han aldri imot ei e-postadresse eller ein e-posttype. Han
-- får id-en til ei bestilling og spør denne funksjonen kva som skal sendast.
-- Svaret kjem frå statusen og frå det som alt er sendt, og kvar e-post kan gå
-- éin gong per bestilling. Då er kvart kall trygt å gjenta.
--
-- Berre service_role kan kalle desse. Tenestenøkkelen ligg i Supabase og
-- forlèt aldri tenaren.

create or replace function public.pipe_email_claim(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_settings public.pipe_settings;
  v_office text;
  v_customer text;
  v_due text[] := array[]::text[];
  v_type text;
  v_to text;
  v_emails jsonb := '[]'::jsonb;
begin
  -- Låsen: to kall om same bestilling ventar på kvarandre her, og den andre ser
  -- rada den første sette inn.
  select * into v_order from public.pipe_orders where id = p_order_id for update;
  if not found or v_order.kind <> 'bestilling' then
    return jsonb_build_object('emails', '[]'::jsonb);
  end if;

  select * into v_settings from public.pipe_settings where id = 1;
  v_office := lower(coalesce(nullif(btrim(v_settings.order_email), ''), nullif(btrim(v_settings.email), '')));
  v_customer := lower(v_order.customer_email);

  /*
   * BERRE FERSKE E-POSTAR.
   *
   * Blir e-post slått på ein månad etter at bestillingane kom i gang, skal
   * ingen få ei kvittering på noko dei bestilte for fire veker sidan.
   */
  if v_order.created_at > now() - interval '24 hours' then
    v_due := v_due || 'kvittering'::text;
    if v_office is not null then
      v_due := v_due || 'kontor'::text;
    end if;
  end if;
  -- «behandlet», ikkje «levert»: er bestillinga henta før e-posten gjekk, skal
  -- kunden ikkje få beskjed om at ho er klar.
  if v_order.status = 'behandlet' and v_order.stock_drawn_at > now() - interval '24 hours' then
    v_due := v_due || 'klar'::text;
  end if;
  if v_order.status = 'avvist' and v_order.handled_at > now() - interval '24 hours' then
    v_due := v_due || 'avvist'::text;
  end if;

  /*
   * LÅSEN MOT KAPPLØP MELLOM ULIKE BESTILLINGAR.
   *
   * Begge taka i løkka under er ei teljing følgt av ein insert, utan noko som
   * bind dei saman. Rad-låsen øvst («for update») gjeld berre DENNE eine
   * bestillinga – to samtidige kall for to ULIKE bestillingar kan begge telje
   * under grensa før nokon av dei har sett inn rada si, og begge sleppe
   * gjennom. Denne låsen gjer kalla serielle på tvers av bestillingar òg, og
   * transaksjonsomfanget (xact) sleppar han automatisk når funksjonen er
   * ferdig, anten ho lykkast eller feilar.
   */
  perform pg_advisory_xact_lock(hashtext('pipe_email_claim'));

  foreach v_type in array v_due loop
    /*
     * EIN LÅS INGEN KJEM TIL Å SLEPPE.
     *
     * Ei rad utan sent_at som er eldre enn eit kvarter, høyrer til eit kall som
     * aldri kom i mål: funksjonen døydde mellom kravet og sendinga, eller svaret
     * på kravet kom aldri fram. Ingen kjem til å merkje eller sleppe henne, så ho
     * blir fjerna her, og e-posten kan krevjast på nytt. Eit kvarter er langt
     * over kor lenge ein kantfunksjon får leve.
     */
    delete from public.pipe_order_emails
     where order_id = p_order_id and type = v_type
       and sent_at is null and claimed_at < now() - interval '15 minutes';

    continue when exists (
      select 1 from public.pipe_order_emails where order_id = p_order_id and type = v_type
    );

    v_to := case when v_type = 'kontor' then v_office else v_customer end;

    -- Døgntaket: under gratisgrensa hos Resend på 100.
    exit when (
      select count(*) from public.pipe_order_emails where claimed_at > now() - interval '24 hours'
    ) >= 90;

    -- Taket per mottakar. Kontorets adresse tel ikkje: ein travel dag skal ikkje
    -- stengje kontoret ute frå sine eigne varsel.
    continue when v_type <> 'kontor' and (
      select count(*) from public.pipe_order_emails
       where recipient = v_to and type <> 'kontor' and claimed_at > now() - interval '24 hours'
    ) >= 10;

    insert into public.pipe_order_emails (order_id, type, recipient)
    values (p_order_id, v_type, v_to)
    on conflict (order_id, type) do nothing;

    if found then
      v_emails := v_emails || jsonb_build_object('type', v_type, 'to', v_to);
    end if;
  end loop;

  if jsonb_array_length(v_emails) = 0 then
    return jsonb_build_object('emails', v_emails);
  end if;

  return jsonb_build_object(
    'emails', v_emails,
    'order', jsonb_build_object(
      'id', v_order.id,
      'order_number', v_order.order_number,
      'created_at', v_order.created_at,
      'status', v_order.status,
      'pickup_date', v_order.pickup_date,
      'pickup_now', v_order.pickup_now,
      'customer_type', v_order.customer_type,
      'customer_name', v_order.customer_name,
      'customer_email', v_order.customer_email,
      'customer_phone', v_order.customer_phone,
      'company', v_order.company,
      'org_number', v_order.org_number,
      'billing_address', v_order.billing_address,
      'comment', v_order.comment,
      'customer_message', v_order.customer_message,
      'total', v_order.total
    ),
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', l.name, 'dimension', l.dimension, 'sku', l.sku, 'unit', l.unit,
        'quantity', l.quantity, 'unit_price', l.unit_price, 'line_total', l.line_total,
        'stock', t.stock
      ) order by l.sort_order)
      from public.pipe_order_lines l
      left join public.pipe_types t on t.id = l.pipe_type_id
      where l.order_id = p_order_id
    ), '[]'::jsonb),
    'company', jsonb_build_object(
      'name', v_settings.company_name,
      'org_number', v_settings.org_number,
      'address', v_settings.address,
      'phone', v_settings.phone,
      'email', v_settings.email,
      'pickup_note', v_settings.pickup_note,
      'vat_rate', v_settings.vat_rate,
      'payment_terms_days', v_settings.payment_terms_days
    )
  );
end;
$$;

create or replace function public.pipe_email_mark_sent(p_order_id uuid, p_type text, p_provider_id text default null)
returns void
language sql
security definer
set search_path = public
as $$
  update public.pipe_order_emails
     set sent_at = now(), provider_id = p_provider_id
   where order_id = p_order_id and type = p_type;
$$;

-- Angre-steget. Utan det ville eit nettbrot hos Resend låst e-posten ute for
-- godt: rada stod, e-posten kom aldri, og ingen kunne be om henne att. Ei
-- sendt rad blir aldri fjerna.
create or replace function public.pipe_email_release(p_order_id uuid, p_type text)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.pipe_order_emails
   where order_id = p_order_id and type = p_type and sent_at is null;
$$;

revoke all on function public.pipe_email_claim(uuid) from public, anon, authenticated;
revoke all on function public.pipe_email_mark_sent(uuid, text, text) from public, anon, authenticated;
revoke all on function public.pipe_email_release(uuid, text) from public, anon, authenticated;
grant execute on function public.pipe_email_claim(uuid) to service_role;
grant execute on function public.pipe_email_mark_sent(uuid, text, text) to service_role;
grant execute on function public.pipe_email_release(uuid, text) to service_role;

-- ══════════════════════════════════════════════════════════════════════
-- 20260928100000_uttak_pa_brukaren.sql
-- ══════════════════════════════════════════════════════════════════════

-- Uttak på brukaren, og e-post frå kundane.
--
-- Ein kunde utan innlogging må skrive noko i e-postfeltet. Har han ingen
-- e-post, er «ingen» godt nok – feltet har ingen formatsjekk med vilje.
--
-- Ein tilsett som er logga inn, blir registrert på brukaren sin. Namn og e-post
-- kjem frå innlogginga, ikkje frå skjemaet, så eit uttak kan ikkje førast på
-- nokon andre. Han skriv berre kva jobb eller prosjekt varene skal til, og
-- fakturagrunnlaget samlar uttaka under jobben.
--
-- Lagerendringar har alltid lagra brukaren (created_by), men berre som ein
-- uuid ingen i panelet kan lese. No står namnet der òg.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

-- Kven tok ut. Null for kundar utan innlogging.
alter table public.pipe_orders add column if not exists created_by uuid;

comment on column public.pipe_orders.created_by is
  'Den innlogga brukaren som tok ut. Null for kundar utan innlogging. Blir sett av pipe_submit_order, aldri av klienten.';

/*
 * Namnet på den innlogga: frå system_users, elles e-posten. Null utan innlogging.
 *
 * SECURITY DEFINER fordi system_users berre kan lesast av ein superadmin – og
 * ein lagermann skal likevel kunne sjå sitt eige namn.
 */
create or replace function public.hm_mitt_namn()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when auth.uid() is null then null
    else coalesce(
      (select nullif(btrim(s.full_name), '')
         from public.system_users s
        where lower(s.email) = lower(auth.jwt() ->> 'email')
        limit 1),
      nullif(auth.jwt() ->> 'email', '')
    )
  end
$$;

revoke all on function public.hm_mitt_namn() from public, anon;
grant execute on function public.hm_mitt_namn() to authenticated;

/* Den innlogga, slik kassen viser han: «Registreres på deg: Leif Lager». */
create or replace function public.hm_meg()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case
    when auth.uid() is null then null
    else jsonb_build_object('epost', auth.jwt() ->> 'email', 'navn', public.hm_mitt_namn())
  end
$$;

revoke all on function public.hm_meg() from public, anon;
grant execute on function public.hm_meg() to authenticated;

/*
 * Namnet i lagerloggen.
 *
 * Som standardverdi, så kvar funksjon som skriv i loggen får det med utan å
 * måtte rettast: justering, varemottak, telling, uttak og sletting. Verdien
 * blir rekna ut i funksjonen som skriv, og han har rett til å kalle
 * hm_mitt_namn sjølv om den som ringde, ikkje har det.
 */
alter table public.pipe_stock_log add column if not exists created_by_name text;
alter table public.pipe_stock_log alter column created_by_name set default public.hm_mitt_namn();

-- Uttaket og godkjenninga av ei bestilling skreiv loggen utan created_by. Med
-- standardverdi får dei brukaren òg; funksjonane som sender han sjølv, gjer
-- som før.
alter table public.pipe_stock_log alter column created_by set default auth.uid();

-- Dei gamle radene: brukaren står der alt som uuid. auth.users finst i
-- Supabase, men ikkje i testbasen, så oppslaget står i ein vakt.
do $$
begin
  if to_regclass('auth.users') is not null then
    update public.pipe_stock_log l
       set created_by_name = coalesce(nullif(btrim(s.full_name), ''), u.email)
      from auth.users u
      left join public.system_users s on lower(s.email) = lower(u.email)
     where l.created_by = u.id
       and l.created_by_name is null;
  end if;
end $$;

/*
 * Uttaket, med to nye reglar.
 *
 * Same signatur som før, så grensesnittet treng ikkje vite om basen er
 * oppdatert. Rekkjefølgja på sjekkane er med vilje: namn, så e-post eller jobb,
 * så handlekurva. Då kan check:db prøve e-postkravet med ei tom kurv, utan å
 * lage eit uttak i den levande basen.
 */
create or replace function public.pipe_submit_order(
  p_customer_name text,
  p_lines jsonb,
  p_customer_phone text default null,
  p_customer_email text default null,
  p_company text default null,
  p_project text default null,
  p_comment text default null,
  p_signature text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line jsonb;
  v_type public.pipe_types;
  v_qty numeric;
  v_total numeric := 0;
  v_i integer := 0;
  v_name text;
  v_email text;
  v_innlogga boolean := auth.uid() is not null;
  v_lines_out jsonb := '[]'::jsonb;
  v_balance numeric;
begin
  if v_innlogga then
    -- Ein tilsett: registrert på brukaren, uansett kva skjemaet sende.
    v_name := public.hm_mitt_namn();
    v_email := nullif(auth.jwt() ->> 'email', '');
  else
    v_name := nullif(btrim(coalesce(p_customer_name, '')), '');
    v_email := nullif(btrim(coalesce(p_customer_email, '')), '');
  end if;

  if v_name is null then
    raise exception 'Navn må fylles ut';
  end if;

  if v_innlogga then
    if nullif(btrim(coalesce(p_project, '')), '') is null then
      raise exception 'Skriv hvilken jobb eller hvilket prosjekt varene skal til';
    end if;
  elsif v_email is null then
    raise exception 'E-post må fylles ut. Har du ikke e-post, skriv «ingen».';
  end if;

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Handlekurven er tom';
  end if;

  -- Tak på tal linjer: skjemaet kan ikkje lage så mange, så dette er ei sperre
  -- mot at nokon sender inn tusenvis av linjer rett mot funksjonen.
  if jsonb_array_length(p_lines) > 100 then
    raise exception 'For mange varelinjer';
  end if;

  insert into public.pipe_orders (
    customer_name, customer_phone, customer_email, company, project, comment, signature, created_by
  ) values (
    v_name,
    nullif(btrim(coalesce(p_customer_phone, '')), ''),
    v_email,
    nullif(btrim(coalesce(p_company, '')), ''),
    nullif(btrim(coalesce(p_project, '')), ''),
    nullif(btrim(coalesce(p_comment, '')), ''),
    nullif(p_signature, ''),
    auth.uid()
  )
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_qty := round((v_line ->> 'quantity')::numeric, 2);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;
    if v_qty > 100000 then
      raise exception 'Mengden er urimelig stor';
    end if;

    select * into v_type from public.pipe_types where id = (v_line ->> 'pipe_type_id')::uuid;
    if not found then
      raise exception 'Ukjent rørtype i handlekurven';
    end if;
    if not v_type.active then
      raise exception 'Varen % er ikke tilgjengelig', v_type.name;
    end if;

    v_i := v_i + 1;

    insert into public.pipe_order_lines (
      order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order
    ) values (
      v_order.id, v_type.id, v_type.name, v_type.dimension, v_type.sku, v_type.unit,
      v_qty, v_type.price,
      case when v_type.price is null then null else round(v_type.price * v_qty, 2) end,
      v_i
    );

    if v_type.price is not null then
      v_total := v_total + round(v_type.price * v_qty, 2);
    end if;

    -- Uttaket blir trekt frå med ein gong. Beholdninga får gå i minus:
    -- det er reell informasjon om at nokon har teke meir enn lageret viste.
    update public.pipe_types
      set stock = stock - v_qty
      where id = v_type.id
      returning stock into v_balance;

    insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
    values (v_type.id, v_type.name, -v_qty, v_balance, 'bestilling', v_order.id,
            'Bestilling #' || v_order.order_number);

    v_lines_out := v_lines_out || jsonb_build_object(
      'name', v_type.name,
      'dimension', v_type.dimension,
      'sku', v_type.sku,
      'unit', v_type.unit,
      'quantity', v_qty,
      'unit_price', v_type.price,
      'line_total', case when v_type.price is null then null else round(v_type.price * v_qty, 2) end
    );
  end loop;

  update public.pipe_orders set total = v_total where id = v_order.id returning * into v_order;

  return jsonb_build_object(
    'id', v_order.id,
    'order_number', v_order.order_number,
    'created_at', v_order.created_at,
    'customer_name', v_order.customer_name,
    'company', v_order.company,
    'project', v_order.project,
    'comment', v_order.comment,
    'total', v_order.total,
    'lines', v_lines_out
  );
end;
$$;

revoke all on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text) from public;
grant execute on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text) to anon, authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261012100000_prosjektnummer_fra_smartdok.sql
-- ══════════════════════════════════════════════════════════════════════

-- Prosjektnummer fra SmartDok.
--
-- Adminbordet holder én prosjektliste for alle appene og synker den hit, med
-- SmartDok-nummeret som project_number (2026117 og så videre). Telleren startet
-- på 1, og prosjekter som opprettes her hentes inn i den felles lista med
-- nummeret sitt. Da ville rørlagerets prosjekt 1, 2, 3 blitt prosjekter med
-- nummer 1, 2, 3 i tilbud, lager og utleie.
--
-- Fra 9000001 kolliderer telleren ikke med SmartDok, som nummererer år + løpenummer,
-- og et prosjekt som er opprettet her er lett å kjenne igjen på nummeret.
--
-- Rører ikke prosjekter som alt finnes: setval flytter bare neste verdi.

select setval(
  'public.projects_project_number_seq',
  greatest(9000000, (select coalesce(max(project_number), 0) from public.projects where project_number >= 9000000)),
  true
);

-- ══════════════════════════════════════════════════════════════════════
-- 20261013100000_passordbytte.sql
-- ══════════════════════════════════════════════════════════════════════

-- Eige passord ved første innlogging.
--
-- Superadmin vel eit mellombels passord når han opprettar ein brukar, eller
-- når han set eit nytt frå nøkkelikonet. Det passordet kjenner han sjølv, så
-- den tilsette skal velje sitt eige før han kjem vidare. Serverfunksjonen
-- opprett-bruker set merket; den tilsette fjernar det når passordet er bytt.
--
-- Merket er ei vakt i appen, ikkje i innlogginga til Supabase. Ein som kan
-- kalle hm_passord_byttet() direkte, kan fjerne sitt eige merke utan å byte –
-- men då står han berre att med eit passord superadmin kjenner. Det skadar
-- ingen andre enn han sjølv, og eit merke han ikkje kan røre ville kravd at
-- passordbytet gjekk gjennom ein serverfunksjon i staden for rett til Supabase.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

alter table public.system_users add column if not exists ma_bytte_passord boolean not null default false;

comment on column public.system_users.ma_bytte_passord is
  'Sant til brukaren har valt sitt eige passord. Blir sett av opprett-bruker når superadmin gir eit mellombels passord.';

/*
 * Må den innlogga byte passord før han kjem vidare?
 *
 * SECURITY DEFINER fordi system_users berre kan lesast av ein superadmin. Ein
 * brukar utan rad i registeret – til dømes superadmin sjølv – får false.
 */
create or replace function public.hm_ma_bytte_passord()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select s.ma_bytte_passord
       from public.system_users s
      where lower(s.email) = lower(auth.jwt() ->> 'email')
      limit 1),
    false
  )
$$;

revoke all on function public.hm_ma_bytte_passord() from public, anon;
grant execute on function public.hm_ma_bytte_passord() to authenticated;

/*
 * Den innlogga har valt sitt eige passord.
 *
 * Rører berre rada med e-posten frå innlogginga. Ingen parameter, så det finst
 * ingen måte å peike funksjonen på nokon andre.
 */
create or replace function public.hm_passord_byttet()
returns void
language sql
volatile
security definer
set search_path = public
as $$
  update public.system_users
     set ma_bytte_passord = false
   where lower(email) = lower(auth.jwt() ->> 'email')
     and ma_bytte_passord
$$;

revoke all on function public.hm_passord_byttet() from public, anon;
grant execute on function public.hm_passord_byttet() to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261013110000_annet_forslag.sql
-- ══════════════════════════════════════════════════════════════════════

-- «Annet»: det katalogen manglar, med eigne ord, rett i kurva.
--
-- Ei annet-linje går med uttaket eller bestillinga som ei vanleg linje, men
-- utan vare og utan pris, og blir samstundes eit forslag til kontoret: opprett
-- vara i katalogen, eller set berre pris på denne eine linja. Over tid fyller
-- katalogen seg med det folk faktisk tek.
--
-- Design: docs/superpowers/specs/2026-10-13-annet-forslag-design.md


-- ── 1. Linja veit at ho er «annet» ──
--
-- pipe_type_id = null tyder i dag òg «katalogvara er sletta» (on delete set
-- null). Dei to skal ikkje forvekslast: ei sletta vare er ikkje eit forslag.

alter table public.pipe_order_lines
  add column if not exists is_annet boolean not null default false;


-- ── 2. Forslaga ──
--
-- Éi rad per annet-linje. Forslaget overlever at ordren blir sletta: det er
-- tilbakemeldinga som er verdien, ikkje ordren.

create table if not exists public.pipe_suggestions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  order_id uuid references public.pipe_orders(id) on delete set null,
  order_line_id uuid references public.pipe_order_lines(id) on delete set null,
  name text not null check (length(name) between 1 and 120),
  dimension text check (length(dimension) <= 60),
  unit text not null check (unit in ('m', 'stk')),
  quantity numeric not null check (quantity > 0),
  note text check (length(note) <= 300),
  from_employee boolean not null default false,
  submitted_by text,
  status text not null default 'ny' check (status in ('ny', 'opprettet', 'engangs', 'avvist')),
  pipe_type_id uuid references public.pipe_types(id) on delete set null,
  handled_at timestamptz,
  handled_by uuid
);

create index if not exists idx_pipe_suggestions_status on public.pipe_suggestions (status, created_at desc);
create index if not exists idx_pipe_suggestions_order on public.pipe_suggestions (order_id);

alter table public.pipe_suggestions enable row level security;

drop policy if exists "pipe_suggestions les" on public.pipe_suggestions;
create policy "pipe_suggestions les" on public.pipe_suggestions
  for select to authenticated using (public.hm_er_kontor());

drop policy if exists "pipe_suggestions endre" on public.pipe_suggestions;
create policy "pipe_suggestions endre" on public.pipe_suggestions
  for update to authenticated using (public.hm_er_kontor()) with check (public.hm_er_kontor());

-- Ingen insert- eller delete-regel: radene blir skrivne av innsendingsfunksjonane,
-- som køyrer med eigaren sine rettar, og kontoret lukkar forslag i staden for å
-- slette dei.
revoke all on public.pipe_suggestions from public, anon, authenticated;
grant select, update on public.pipe_suggestions to authenticated;


-- ── 3. Éi annet-linje, felles for uttak og bestilling ──
--
-- Validerer, skriv linja og forslaget, og gir tilbake linja slik kvitteringa
-- viser henne. Lageret blir ikkje rørt: det finst inga vare å trekkje frå.

create or replace function public.pipe_annet_linje(
  p_order_id uuid,
  p_line jsonb,
  p_sort integer,
  p_submitted_by text
)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  v_a jsonb := p_line -> 'annet';
  v_name text;
  v_dim text;
  v_unit text;
  v_note text;
  v_qty numeric;
  v_line_id uuid;
begin
  -- Typen før feltene: ->> på noko anna enn eit objekt gir ein engelsk
  -- Postgres-feil og ikkje ei melding kunden forstår.
  if coalesce(jsonb_typeof(v_a), '') <> 'object' then
    raise exception 'Ugyldig linje i kurven';
  end if;

  v_name := nullif(btrim(coalesce(v_a ->> 'name', '')), '');
  v_dim := nullif(btrim(coalesce(v_a ->> 'dimension', '')), '');
  v_unit := lower(btrim(coalesce(v_a ->> 'unit', '')));
  v_note := nullif(btrim(coalesce(v_a ->> 'note', '')), '');

  if v_name is null then
    raise exception 'Skriv hva varen er';
  end if;
  if length(v_name) > 120 then
    raise exception 'Navnet på varen er for langt (høyst 120 tegn)';
  end if;
  if length(coalesce(v_dim, '')) > 60 then
    raise exception 'Dimensjonen er for lang (høyst 60 tegn)';
  end if;
  if v_unit not in ('m', 'stk') then
    raise exception 'Velg meter eller stykk';
  end if;
  if length(coalesce(v_note, '')) > 300 then
    raise exception 'Merknaden er for lang (høyst 300 tegn)';
  end if;

  if coalesce(p_line ->> 'quantity', '') !~ '^[0-9]+(\.[0-9]+)?$' then
    raise exception 'Ugyldig mengde på en av linjene';
  end if;
  v_qty := round((p_line ->> 'quantity')::numeric, 2);
  if v_qty <= 0 then
    raise exception 'Ugyldig mengde på en av linjene';
  end if;
  if v_qty > 100000 then
    raise exception 'Mengden er urimelig stor';
  end if;

  insert into public.pipe_order_lines (
    order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order, is_annet
  ) values (
    p_order_id, null, v_name, v_dim, null, v_unit, v_qty, null, null, p_sort, true
  )
  returning id into v_line_id;

  insert into public.pipe_suggestions (
    order_id, order_line_id, name, dimension, unit, quantity, note, from_employee, submitted_by
  ) values (
    p_order_id, v_line_id, v_name, v_dim, v_unit, v_qty, v_note, auth.uid() is not null, p_submitted_by
  );

  return jsonb_build_object(
    'name', v_name,
    'dimension', v_dim,
    'sku', null,
    'unit', v_unit,
    'quantity', v_qty,
    'unit_price', null,
    'line_total', null,
    'annet', true
  );
end;
$$;

-- Berre for innsendingsfunksjonane, som køyrer som eigaren. Kalla direkte ville
-- ho skrive linjer på kven som helst si ordre.
revoke all on function public.pipe_annet_linje(uuid, jsonb, integer, text) from public, anon, authenticated;


-- Tal annet-linjer i ei innsending. Tak på ti: nok til ein travel dag på
-- lageret, og ei sperre mot at forslagslista blir fylt av eitt skript.
create or replace function public.pipe_tal_annet(p_lines jsonb)
returns integer
language sql
immutable
set search_path = public
as $$
  select count(*)::integer from jsonb_array_elements(p_lines) e where e ? 'annet';
$$;

revoke all on function public.pipe_tal_annet(jsonb) from public, anon, authenticated;


-- ── 4. Uttaket ──
--
-- Same signatur og same reglar som 20260928100000_uttak_pa_brukaren.sql. Det
-- nye er greina for annet-linjer og at svarlinjene seier om dei er det.

create or replace function public.pipe_submit_order(
  p_customer_name text,
  p_lines jsonb,
  p_customer_phone text default null,
  p_customer_email text default null,
  p_company text default null,
  p_project text default null,
  p_comment text default null,
  p_signature text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line jsonb;
  v_type public.pipe_types;
  v_qty numeric;
  v_total numeric := 0;
  v_i integer := 0;
  v_name text;
  v_email text;
  v_innlogga boolean := auth.uid() is not null;
  v_lines_out jsonb := '[]'::jsonb;
  v_balance numeric;
begin
  if v_innlogga then
    -- Ein tilsett: registrert på brukaren, uansett kva skjemaet sende.
    v_name := public.hm_mitt_namn();
    v_email := nullif(auth.jwt() ->> 'email', '');
  else
    v_name := nullif(btrim(coalesce(p_customer_name, '')), '');
    v_email := nullif(btrim(coalesce(p_customer_email, '')), '');
  end if;

  if v_name is null then
    raise exception 'Navn må fylles ut';
  end if;

  if v_innlogga then
    if nullif(btrim(coalesce(p_project, '')), '') is null then
      raise exception 'Skriv hvilken jobb eller hvilket prosjekt varene skal til';
    end if;
  elsif v_email is null then
    raise exception 'E-post må fylles ut. Har du ikke e-post, skriv «ingen».';
  end if;

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Handlekurven er tom';
  end if;

  -- Tak på tal linjer: skjemaet kan ikkje lage så mange, så dette er ei sperre
  -- mot at nokon sender inn tusenvis av linjer rett mot funksjonen.
  if jsonb_array_length(p_lines) > 100 then
    raise exception 'For mange varelinjer';
  end if;
  if public.pipe_tal_annet(p_lines) > 10 then
    raise exception 'Høyst 10 «annet»-linjer per uttak';
  end if;

  insert into public.pipe_orders (
    customer_name, customer_phone, customer_email, company, project, comment, signature, created_by
  ) values (
    v_name,
    nullif(btrim(coalesce(p_customer_phone, '')), ''),
    v_email,
    nullif(btrim(coalesce(p_company, '')), ''),
    nullif(btrim(coalesce(p_project, '')), ''),
    nullif(btrim(coalesce(p_comment, '')), ''),
    nullif(p_signature, ''),
    auth.uid()
  )
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_i := v_i + 1;

    if v_line ? 'annet' then
      v_lines_out := v_lines_out || public.pipe_annet_linje(v_order.id, v_line, v_i, v_name);
      continue;
    end if;

    v_qty := round((v_line ->> 'quantity')::numeric, 2);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;
    if v_qty > 100000 then
      raise exception 'Mengden er urimelig stor';
    end if;

    select * into v_type from public.pipe_types where id = (v_line ->> 'pipe_type_id')::uuid;
    if not found then
      raise exception 'Ukjent rørtype i handlekurven';
    end if;
    if not v_type.active then
      raise exception 'Varen % er ikke tilgjengelig', v_type.name;
    end if;

    insert into public.pipe_order_lines (
      order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order
    ) values (
      v_order.id, v_type.id, v_type.name, v_type.dimension, v_type.sku, v_type.unit,
      v_qty, v_type.price,
      case when v_type.price is null then null else round(v_type.price * v_qty, 2) end,
      v_i
    );

    if v_type.price is not null then
      v_total := v_total + round(v_type.price * v_qty, 2);
    end if;

    -- Uttaket blir trekt frå med ein gong. Beholdninga får gå i minus:
    -- det er reell informasjon om at nokon har teke meir enn lageret viste.
    update public.pipe_types
      set stock = stock - v_qty
      where id = v_type.id
      returning stock into v_balance;

    insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
    values (v_type.id, v_type.name, -v_qty, v_balance, 'bestilling', v_order.id,
            'Bestilling #' || v_order.order_number);

    v_lines_out := v_lines_out || jsonb_build_object(
      'name', v_type.name,
      'dimension', v_type.dimension,
      'sku', v_type.sku,
      'unit', v_type.unit,
      'quantity', v_qty,
      'unit_price', v_type.price,
      'line_total', case when v_type.price is null then null else round(v_type.price * v_qty, 2) end,
      'annet', false
    );
  end loop;

  update public.pipe_orders set total = v_total where id = v_order.id returning * into v_order;

  return jsonb_build_object(
    'id', v_order.id,
    'order_number', v_order.order_number,
    'created_at', v_order.created_at,
    'customer_name', v_order.customer_name,
    'company', v_order.company,
    'project', v_order.project,
    'comment', v_order.comment,
    'total', v_order.total,
    'lines', v_lines_out
  );
end;
$$;

revoke all on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text) from public;
grant execute on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text) to anon, authenticated;


-- ── 5. Bestillinga ──
--
-- Same signatur og same reglar som 20260924100100_bestilling_funksjonar.sql.
-- Ei annet-linje er ein førespurnad: ho tel ikkje i summen kunden bind seg
-- til, og kontoret kan ikkje godkjenne før ho har fått pris (sjå punkt 7).

create or replace function public.pipe_submit_pickup_order(
  p_customer_type text,
  p_customer_name text,
  p_customer_email text,
  p_lines jsonb,
  p_customer_phone text default null,
  p_company text default null,
  p_org_number text default null,
  p_billing_address text default null,
  p_pickup_now boolean default false,
  p_pickup_date date default null,
  p_comment text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_settings public.pipe_settings;
  v_type text := lower(btrim(coalesce(p_customer_type, '')));
  v_name text := nullif(btrim(coalesce(p_customer_name, '')), '');
  v_email text := lower(nullif(btrim(coalesce(p_customer_email, '')), ''));
  v_phone text := nullif(btrim(coalesce(p_customer_phone, '')), '');
  v_company text := nullif(btrim(coalesce(p_company, '')), '');
  v_org text := nullif(regexp_replace(coalesce(p_org_number, ''), '\s', '', 'g'), '');
  v_address text := nullif(btrim(coalesce(p_billing_address, '')), '');
  v_comment text := nullif(btrim(coalesce(p_comment, '')), '');
  v_now boolean := coalesce(p_pickup_now, false);
  -- Norsk dato, ikkje UTC: mellom midnatt og klokka to om natta er «i dag» i
  -- UTC framleis i går, og då ville ein kunde som bestilte klokka ett fått
  -- beskjed om at dagen hans er tilbake i tid.
  v_today date := (now() at time zone 'Europe/Oslo')::date;
  v_pickup date;
  v_order public.pipe_orders;
  v_line jsonb;
  v_pipe public.pipe_types;
  v_qty numeric;
  v_total numeric := 0;
  v_i integer := 0;
begin
  select * into v_settings from public.pipe_settings where id = 1;
  if not coalesce(v_settings.accept_orders, false) then
    raise exception 'Vi tar ikke imot bestillinger på nett akkurat nå';
  end if;

  if v_type not in ('privat', 'bedrift') then
    raise exception 'Velg om du bestiller som privatperson eller bedrift';
  end if;

  if v_name is null then
    raise exception 'Navn må fylles ut';
  end if;
  if length(v_name) > 100 then
    raise exception 'Navnet er for langt (høyst 100 tegn)';
  end if;

  if v_email is null then
    raise exception 'E-post må fylles ut';
  end if;
  -- Same mønster som i supabase/functions/_shared/epostadresse.ts, der det står
  -- kvifor det er strengt. Endrar du det eine, endrar du det andre.
  if length(v_email) > 254
     or v_email !~ '^[A-Za-z0-9_+-]+(\.[A-Za-z0-9_+-]+)*@[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*\.[A-Za-z]{2,}$' then
    raise exception 'E-postadressen ser ikke riktig ut';
  end if;

  if v_phone is null and coalesce(v_settings.require_phone, true) then
    raise exception 'Telefonnummer må fylles ut';
  end if;
  if length(coalesce(v_phone, '')) > 30 then
    raise exception 'Telefonnummeret er for langt';
  end if;

  if v_type = 'bedrift' then
    if v_company is null then
      raise exception 'Firmanavn må fylles ut';
    end if;
    if length(v_company) > 120 then
      raise exception 'Firmanavnet er for langt (høyst 120 tegn)';
    end if;
    if not public.hm_orgnr_gyldig(v_org) then
      raise exception 'Organisasjonsnummeret er ikke gyldig';
    end if;
    -- Ein bedrift blir fakturert på org.nr. Ei adresse som følgde med frå
    -- skjemaet, blir ikkje lagra: ingen har bede om henne.
    v_address := null;
  else
    if v_address is null then
      raise exception 'Fakturaadresse må fylles ut';
    end if;
    if length(v_address) > 200 then
      raise exception 'Adressen er for lang (høyst 200 tegn)';
    end if;
    v_company := null;
    v_org := null;
  end if;

  if length(coalesce(v_comment, '')) > 1000 then
    raise exception 'Kommentaren er for lang (høyst 1000 tegn)';
  end if;

  if v_now then
    v_pickup := v_today;
  else
    v_pickup := p_pickup_date;
    if v_pickup is null then
      raise exception 'Velg hvilken dag du vil hente';
    end if;
    if v_pickup < v_today then
      raise exception 'Hentedagen kan ikke være tilbake i tid';
    end if;
    if v_pickup > v_today + 90 then
      raise exception 'Hentedagen kan være høyst 90 dager fram';
    end if;
  end if;

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Bestillingen er tom';
  end if;
  if jsonb_array_length(p_lines) > 100 then
    raise exception 'For mange varelinjer';
  end if;
  if public.pipe_tal_annet(p_lines) > 10 then
    raise exception 'Høyst 10 «annet»-linjer per bestilling';
  end if;

  /*
   * TAKA og LÅSEN: sjå 20260924100100_bestilling_funksjonar.sql for kvifor.
   */
  perform pg_advisory_xact_lock(hashtext('pipe_submit_pickup_order'));

  if (select count(*) from public.pipe_orders
       where kind = 'bestilling' and customer_email = v_email
         and created_at > now() - interval '24 hours') >= 5 then
    raise exception 'Du har sendt mange bestillinger det siste døgnet. Ring oss, så hjelper vi deg.';
  end if;
  if (select count(*) from public.pipe_orders
       where kind = 'bestilling' and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Vi tar imot veldig mange bestillinger akkurat nå. Prøv igjen om litt.';
  end if;

  insert into public.pipe_orders (
    kind, status, stock_drawn_at, customer_type, customer_name, customer_email, customer_phone,
    company, org_number, billing_address, pickup_date, pickup_now, comment
  ) values (
    'bestilling', 'ny', null, v_type, v_name, v_email, v_phone,
    v_company, v_org, v_address, v_pickup, v_now, v_comment
  )
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_i := v_i + 1;

    if v_line ? 'annet' then
      perform public.pipe_annet_linje(v_order.id, v_line, v_i, v_name);
      continue;
    end if;

    -- Sjekka før castane, så ei oppdikta id eller ein tekst i mengdefeltet gir
    -- ei norsk melding og ikkje ein Postgres-feil på engelsk.
    if coalesce(v_line ->> 'pipe_type_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Ukjent vare i bestillingen';
    end if;
    if coalesce(v_line ->> 'quantity', '') !~ '^[0-9]+(\.[0-9]+)?$' then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;

    v_qty := round((v_line ->> 'quantity')::numeric, 2);
    if v_qty <= 0 then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;
    if v_qty > 100000 then
      raise exception 'Mengden er urimelig stor';
    end if;

    select * into v_pipe from public.pipe_types where id = (v_line ->> 'pipe_type_id')::uuid;
    if not found then
      raise exception 'Ukjent vare i bestillingen';
    end if;
    if not v_pipe.active then
      raise exception 'Varen % er ikke tilgjengelig', v_pipe.name;
    end if;
    -- Ein privatperson skal sjå totalprisen før bestillinga blir send. Ei
    -- katalogvare utan pris kan difor ikkje bestillast på nett. (Ei annet-linje
    -- er noko anna: ho er ein førespurnad, ikkje ein del av det bindande kjøpet.)
    if v_pipe.price is null then
      raise exception 'Varen % kan ikke bestilles på nett. Ring oss for pris.', v_pipe.name;
    end if;

    insert into public.pipe_order_lines (
      order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order
    ) values (
      v_order.id, v_pipe.id, v_pipe.name, v_pipe.dimension, v_pipe.sku, v_pipe.unit,
      v_qty, v_pipe.price, round(v_pipe.price * v_qty, 2), v_i
    );
    v_total := v_total + round(v_pipe.price * v_qty, 2);
  end loop;

  update public.pipe_orders set total = v_total where id = v_order.id;

  return jsonb_build_object('id', v_order.id, 'order_number', v_order.order_number);
end;
$$;

revoke all on function public.pipe_submit_pickup_order(text, text, text, jsonb, text, text, text, text, boolean, date, text) from public;
grant execute on function public.pipe_submit_pickup_order(text, text, text, jsonb, text, text, text, text, boolean, date, text) to anon, authenticated;


-- ── 6. Kunden slår opp bestillinga: linjene seier om dei er annet ──

create or replace function public.pipe_get_pickup_order(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', o.id,
    'order_number', o.order_number,
    'created_at', o.created_at,
    'status', o.status,
    'pickup_date', o.pickup_date,
    'pickup_now', o.pickup_now,
    'customer_type', o.customer_type,
    'customer_name', o.customer_name,
    'customer_email', o.customer_email,
    'customer_phone', o.customer_phone,
    'company', o.company,
    'org_number', o.org_number,
    'billing_address', o.billing_address,
    'comment', o.comment,
    'customer_message', o.customer_message,
    'handled_at', o.handled_at,
    'total', o.total,
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', l.name, 'dimension', l.dimension, 'sku', l.sku, 'unit', l.unit,
        'quantity', l.quantity, 'unit_price', l.unit_price, 'line_total', l.line_total,
        'annet', l.is_annet
      ) order by l.sort_order)
      from public.pipe_order_lines l
      where l.order_id = o.id
    ), '[]'::jsonb),
    -- Når kunden fekk kvittering, klar og avvist. Kontorets varsel er ikkje
    -- kunden si sak.
    'emails', coalesce((
      select jsonb_object_agg(e.type, e.sent_at)
        from public.pipe_order_emails e
       where e.order_id = o.id and e.sent_at is not null and e.type <> 'kontor'
    ), '{}'::jsonb)
  )
  from public.pipe_orders o
  where o.id = p_id and o.kind = 'bestilling';
$$;

revoke all on function public.pipe_get_pickup_order(uuid) from public;
grant execute on function public.pipe_get_pickup_order(uuid) to anon, authenticated;


-- ── 7. Godkjenning: ikkje før annet-linjene har pris ──
--
-- E-posten om at bestillinga er klar, er der kunden får prisen. Ei godkjend
-- bestilling utan pris på ein førespurnad ville sendt ein e-post utan det
-- kunden venta på. Sperra ligg her og ikkje berre i knappen.

create or replace function public.pipe_approve_pickup_order(p_id uuid, p_message text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line record;
  v_balance numeric;
  v_message text := nullif(btrim(coalesce(p_message, '')), '');
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if length(coalesce(v_message, '')) > 1000 then
    raise exception 'Meldingen er for lang (høyst 1000 tegn)';
  end if;

  -- Låsen: to faner som godkjenner samtidig, ventar på kvarandre her. Den andre
  -- ser status 'behandlet' og blir avvist, så lageret blir trekt éin gong.
  select * into v_order from public.pipe_orders where id = p_id for update;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;
  if v_order.kind <> 'bestilling' then
    raise exception 'Dette er et uttak, ikke en bestilling';
  end if;
  if v_order.status <> 'ny' then
    raise exception 'Bestillingen er allerede behandlet';
  end if;
  if exists (
    select 1 from public.pipe_order_lines
     where order_id = p_id and is_annet and unit_price is null
  ) then
    raise exception 'Sett pris på annet-linjene før du godkjenner';
  end if;

  -- Beholdninga får gå i minus, som ved uttak: det er reell informasjon om at
  -- kontoret godkjende meir enn lageret viste.
  for v_line in
    select pipe_type_id, name, quantity from public.pipe_order_lines where order_id = p_id order by sort_order
  loop
    if v_line.pipe_type_id is not null then
      update public.pipe_types set stock = stock - v_line.quantity
        where id = v_line.pipe_type_id
        returning stock into v_balance;

      insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note, created_by)
      values (v_line.pipe_type_id, v_line.name, -v_line.quantity, v_balance, 'bestilling', p_id,
              'Bestilling #' || v_order.order_number || ' godkjent', auth.uid());
    end if;
  end loop;

  -- Status og trekktidspunkt i éi setning. Regelen pipe_orders_bestilling_lager
  -- krev det.
  update public.pipe_orders
     set status = 'behandlet', stock_drawn_at = now(), handled_at = now(),
         handled_by = auth.uid(), customer_message = v_message
   where id = p_id
  returning * into v_order;

  return to_jsonb(v_order);
end;
$$;

revoke all on function public.pipe_approve_pickup_order(uuid, text) from public, anon;
grant execute on function public.pipe_approve_pickup_order(uuid, text) to authenticated;


-- ── 8. Kontoret set pris på éi linje ──
--
-- For annet-linjer, og for ei katalogvare som mangla pris då ho blei teken ut.
-- Ordretotalen blir rekna på nytt frå linjene, så han aldri kjem i utakt med
-- dei. Ein fakturert ordre er låst: grunnlaget er sendt, og ein pris endra
-- etterpå ville ikkje stått på det.

create or replace function public.pipe_price_line(p_line_id uuid, p_unit_price numeric)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line public.pipe_order_lines;
  v_order public.pipe_orders;
  v_price numeric := round(p_unit_price, 2);
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if v_price is null or v_price < 0 then
    raise exception 'Skriv en gyldig pris';
  end if;
  if v_price > 10000000 then
    raise exception 'Prisen er urimelig stor';
  end if;

  select * into v_line from public.pipe_order_lines where id = p_line_id;
  if not found then
    raise exception 'Fant ikke linjen';
  end if;

  -- Låsen på ordren: to som set pris samtidig, får kvar sin total rekna
  -- etter kvarandre og ikkje over kvarandre.
  select * into v_order from public.pipe_orders where id = v_line.order_id for update;
  if v_order.invoice_id is not null then
    raise exception 'Ordren er fakturert. Slett fakturagrunnlaget først.';
  end if;

  update public.pipe_order_lines
     set unit_price = v_price, line_total = round(v_price * quantity, 2)
   where id = p_line_id
  returning * into v_line;

  update public.pipe_orders
     set total = coalesce((
       select sum(line_total) from public.pipe_order_lines where order_id = v_order.id and line_total is not null
     ), 0)
   where id = v_order.id;

  return to_jsonb(v_line);
end;
$$;

revoke all on function public.pipe_price_line(uuid, numeric) from public, anon;
grant execute on function public.pipe_price_line(uuid, numeric) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014100000_ansatt_rolle.sql
-- ══════════════════════════════════════════════════════════════════════

-- Rolla «ansatt», og prosjektet frå ei liste i kassen.
--
-- Ein vanleg tilsett gjer det same som ein kunde: tek rør ut av lageret. Han
-- slepp skjemaet, fordi uttaket blir registrert på brukaren, og vel berre kva
-- prosjekt det skal på. Han ser ikkje adminpanelet.
--
-- Rolla treng ingen endring i tilgangsvakta. hm_er_kontor() er ei kvitliste
-- (admin, kontor, lager), så 'ansatt' gir ingen tilgang til kontoret sine
-- tabellar – akkurat det kommentaren der lova: «en rolle ingen har tenkt på skal
-- ikke gi tilgang til fakturagrunnlag og innkjøpspriser».
--
-- Det nye er lista over prosjekt og at uttaket kan peike på eitt av dei.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

-- ── 1. Kva prosjekt uttaket gjekk til ──

alter table public.pipe_orders add column if not exists project_id uuid;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pipe_orders_project_id_fkey') then
    alter table public.pipe_orders
      add constraint pipe_orders_project_id_fkey
      foreign key (project_id) references public.projects(id) on delete set null;
  end if;
end $$;

create index if not exists idx_pipe_orders_project on public.pipe_orders (project_id);

comment on column public.pipe_orders.project_id is
  'Prosjektet ein tilsett valde i kassen. Null for kundar, og for «Annet – skriv selv». Teksten i project blir skriven av basen frå prosjektet, ikkje av klienten.';


-- ── 2. Lista i kassen ──

/*
 * Nummer og namn på dei aktive prosjekta, for alle som står i brukarregisteret.
 *
 * SECURITY DEFINER fordi projects berre kan lesast av kontoret og av dei som er
 * med på prosjektet. Ein tilsett skal kunne føre eit uttak på kva jobb som helst,
 * men treng ikkje sjå meir enn det han vel mellom: ikkje adresse, kunde eller
 * notat.
 *
 * hm_rolle() er null for ein som har registrert seg sjølv utan at nokon har
 * sleppt han inn – han får ei tom liste.
 */
create or replace function public.pipe_prosjektliste()
returns table (id uuid, project_number bigint, name text)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.project_number, p.name
    from public.projects p
   where p.status = 'aktiv'
     and public.hm_rolle() is not null
   order by p.project_number desc
$$;

revoke all on function public.pipe_prosjektliste() from public, anon;
grant execute on function public.pipe_prosjektliste() to authenticated;

/** Slik eit prosjekt står på uttaket og i fakturagrunnlaget: «9000123 · Storgata 4». */
create or replace function public.pipe_prosjekttekst(p_project_number bigint, p_name text)
returns text
language sql
immutable
set search_path = public
as $$
  select p_project_number::text || ' · ' || btrim(p_name)
$$;


-- ── 3. Uttaket ──
--
-- Same reglar som 20261013110000_annet_forslag.sql, med éin parameter til:
-- p_project_id. Den gamle signaturen blir fjerna, elles ville PostgREST hatt to
-- funksjonar å velje mellom. Den nye parameteren har standardverdi, så ein
-- eldre klient som ikkje sender han, treffer framleis.

drop function if exists public.pipe_submit_order(text, jsonb, text, text, text, text, text, text);

create or replace function public.pipe_submit_order(
  p_customer_name text,
  p_lines jsonb,
  p_customer_phone text default null,
  p_customer_email text default null,
  p_company text default null,
  p_project text default null,
  p_comment text default null,
  p_signature text default null,
  p_project_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line jsonb;
  v_type public.pipe_types;
  v_qty numeric;
  v_total numeric := 0;
  v_i integer := 0;
  v_name text;
  v_email text;
  v_innlogga boolean := auth.uid() is not null;
  v_lines_out jsonb := '[]'::jsonb;
  v_balance numeric;
  v_project_id uuid;
  v_project text := nullif(btrim(coalesce(p_project, '')), '');
  v_prosjekt public.projects;
begin
  if v_innlogga then
    -- Ein tilsett: registrert på brukaren, uansett kva skjemaet sende.
    v_name := public.hm_mitt_namn();
    v_email := nullif(auth.jwt() ->> 'email', '');
  else
    v_name := nullif(btrim(coalesce(p_customer_name, '')), '');
    v_email := nullif(btrim(coalesce(p_customer_email, '')), '');
  end if;

  if v_name is null then
    raise exception 'Navn må fylles ut';
  end if;

  if v_innlogga then
    /*
     * Prosjektet frå lista: teksten blir skriven her, frå prosjektet, ikkje
     * teken frå klienten. Då kan ingen føre eit uttak på «9000123 · Storgata 4»
     * med eit anna namn enn prosjektet har, og fakturagrunnlaget, som samlar på
     * teksten, får same tekst kvar gong.
     */
    if p_project_id is not null then
      select * into v_prosjekt from public.projects where id = p_project_id;
      if not found or v_prosjekt.status <> 'aktiv' then
        raise exception 'Prosjektet finnes ikke eller er avsluttet. Velg et annet.';
      end if;
      v_project_id := v_prosjekt.id;
      v_project := public.pipe_prosjekttekst(v_prosjekt.project_number, v_prosjekt.name);
    elsif v_project is null then
      raise exception 'Velg hvilket prosjekt varene skal på';
    end if;
  elsif v_email is null then
    raise exception 'E-post må fylles ut. Har du ikke e-post, skriv «ingen».';
  end if;
  -- Ein kunde vel ikkje frå lista. Sender ein klient likevel ein id utan
  -- innlogging, blir han ikkje brukt: det ville gitt ut prosjektnamnet på
  -- kvitteringa til kven som helst som gjetta ein uuid.

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Handlekurven er tom';
  end if;

  -- Tak på tal linjer: skjemaet kan ikkje lage så mange, så dette er ei sperre
  -- mot at nokon sender inn tusenvis av linjer rett mot funksjonen.
  if jsonb_array_length(p_lines) > 100 then
    raise exception 'For mange varelinjer';
  end if;
  if public.pipe_tal_annet(p_lines) > 10 then
    raise exception 'Høyst 10 «annet»-linjer per uttak';
  end if;

  insert into public.pipe_orders (
    customer_name, customer_phone, customer_email, company, project, project_id, comment, signature, created_by
  ) values (
    v_name,
    nullif(btrim(coalesce(p_customer_phone, '')), ''),
    v_email,
    nullif(btrim(coalesce(p_company, '')), ''),
    v_project,
    v_project_id,
    nullif(btrim(coalesce(p_comment, '')), ''),
    nullif(p_signature, ''),
    auth.uid()
  )
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_i := v_i + 1;

    if v_line ? 'annet' then
      v_lines_out := v_lines_out || public.pipe_annet_linje(v_order.id, v_line, v_i, v_name);
      continue;
    end if;

    v_qty := round((v_line ->> 'quantity')::numeric, 2);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;
    if v_qty > 100000 then
      raise exception 'Mengden er urimelig stor';
    end if;

    select * into v_type from public.pipe_types where id = (v_line ->> 'pipe_type_id')::uuid;
    if not found then
      raise exception 'Ukjent rørtype i handlekurven';
    end if;
    if not v_type.active then
      raise exception 'Varen % er ikke tilgjengelig', v_type.name;
    end if;

    insert into public.pipe_order_lines (
      order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order
    ) values (
      v_order.id, v_type.id, v_type.name, v_type.dimension, v_type.sku, v_type.unit,
      v_qty, v_type.price,
      case when v_type.price is null then null else round(v_type.price * v_qty, 2) end,
      v_i
    );

    if v_type.price is not null then
      v_total := v_total + round(v_type.price * v_qty, 2);
    end if;

    -- Uttaket blir trekt frå med ein gong. Beholdninga får gå i minus:
    -- det er reell informasjon om at nokon har teke meir enn lageret viste.
    update public.pipe_types
      set stock = stock - v_qty
      where id = v_type.id
      returning stock into v_balance;

    insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
    values (v_type.id, v_type.name, -v_qty, v_balance, 'bestilling', v_order.id,
            'Bestilling #' || v_order.order_number);

    v_lines_out := v_lines_out || jsonb_build_object(
      'name', v_type.name,
      'dimension', v_type.dimension,
      'sku', v_type.sku,
      'unit', v_type.unit,
      'quantity', v_qty,
      'unit_price', v_type.price,
      'line_total', case when v_type.price is null then null else round(v_type.price * v_qty, 2) end,
      'annet', false
    );
  end loop;

  update public.pipe_orders set total = v_total where id = v_order.id returning * into v_order;

  return jsonb_build_object(
    'id', v_order.id,
    'order_number', v_order.order_number,
    'created_at', v_order.created_at,
    'customer_name', v_order.customer_name,
    'company', v_order.company,
    'project', v_order.project,
    'comment', v_order.comment,
    'total', v_order.total,
    'lines', v_lines_out
  );
end;
$$;

revoke all on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text, uuid) from public;
grant execute on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text, uuid) to anon, authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014110000_rett_uttak.sql
-- ══════════════════════════════════════════════════════════════════════

-- Kontoret rettar eit uttak: anna prosjekt, nytt namn på ei annet-linje, eller
-- ei anna vare.
--
-- Eit uttak blir registrert på lageret av den som står der, ofte med hanskar på
-- og ein telefon i handa. Feil prosjekt, «180 rør noe 180mm» og feil rør i
-- kurva er det vanlege, og fram til no var den einaste retten å slette heile
-- uttaket og registrere det på nytt.
--
-- Tre funksjonar, alle berre for kontoret, og alle nektar eit uttak som er
-- fakturert: fakturagrunnlaget er sendt, og det skal stemme med ordren.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.


-- Summen på ordren, rekna frå linjene. Same reknestykke som pipe_price_line.
create or replace function public.pipe_rekn_total(p_order_id uuid)
returns void
language sql
volatile
set search_path = public
as $$
  update public.pipe_orders
     set total = coalesce((
       select sum(line_total) from public.pipe_order_lines where order_id = p_order_id and line_total is not null
     ), 0)
   where id = p_order_id
$$;

revoke all on function public.pipe_rekn_total(uuid) from public, anon, authenticated;


-- ── 1. Anna prosjekt ──
--
-- Med p_project_id blir teksten skriven frå prosjektet, same som i kassen –
-- fakturagrunnlaget samlar på teksten. Utan blir p_project brukt som fritekst.
-- Eit avslutta prosjekt er lov her: uttaket kan vere gamalt, og kontoret veit
-- kva det gjer.

create or replace function public.pipe_bytt_prosjekt(
  p_order_id uuid,
  p_project_id uuid default null,
  p_project text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_prosjekt public.projects;
  v_tekst text := nullif(btrim(coalesce(p_project, '')), '');
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  select * into v_order from public.pipe_orders where id = p_order_id for update;
  if not found then
    raise exception 'Fant ikke uttaket';
  end if;
  if v_order.invoice_id is not null then
    raise exception 'Uttaket er fakturert. Slett fakturagrunnlaget først.';
  end if;

  if p_project_id is not null then
    select * into v_prosjekt from public.projects where id = p_project_id;
    if not found then
      raise exception 'Fant ikke prosjektet';
    end if;
    v_tekst := public.pipe_prosjekttekst(v_prosjekt.project_number, v_prosjekt.name);
  elsif v_tekst is null then
    raise exception 'Velg et prosjekt eller skriv hvor varene skal';
  elsif length(v_tekst) > 200 then
    raise exception 'Prosjektteksten er for lang (høyst 200 tegn)';
  end if;

  update public.pipe_orders
     set project = v_tekst,
         project_id = p_project_id
   where id = p_order_id
  returning * into v_order;

  return jsonb_build_object('project', v_order.project, 'project_id', v_order.project_id);
end;
$$;

revoke all on function public.pipe_bytt_prosjekt(uuid, uuid, text) from public, anon;
grant execute on function public.pipe_bytt_prosjekt(uuid, uuid, text) to authenticated;


-- ── 2. Nytt namn på ei annet-linje ──
--
-- Forslaget følgjer med, så «Opprett vare» under Forslag blir fylt ut med det
-- kontoret faktisk meinte og ikkje med det som blei tasta på lageret.

create or replace function public.pipe_endre_annet(
  p_line_id uuid,
  p_name text,
  p_dimension text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line public.pipe_order_lines;
  v_order public.pipe_orders;
  v_name text := nullif(btrim(coalesce(p_name, '')), '');
  v_dim text := nullif(btrim(coalesce(p_dimension, '')), '');
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if v_name is null then
    raise exception 'Skriv hva varen er';
  end if;
  if length(v_name) > 120 then
    raise exception 'Navnet på varen er for langt (høyst 120 tegn)';
  end if;
  if length(coalesce(v_dim, '')) > 60 then
    raise exception 'Dimensjonen er for lang (høyst 60 tegn)';
  end if;

  select * into v_line from public.pipe_order_lines where id = p_line_id;
  if not found then
    raise exception 'Fant ikke linjen';
  end if;
  if not v_line.is_annet then
    raise exception 'Bare «annet»-linjer kan få nytt navn. Bruk «Bytt vare» på en vare fra katalogen.';
  end if;

  select * into v_order from public.pipe_orders where id = v_line.order_id for update;
  if v_order.invoice_id is not null then
    raise exception 'Uttaket er fakturert. Slett fakturagrunnlaget først.';
  end if;

  update public.pipe_order_lines
     set name = v_name, dimension = v_dim
   where id = p_line_id
  returning * into v_line;

  update public.pipe_suggestions
     set name = v_name, dimension = v_dim
   where order_line_id = p_line_id;

  return to_jsonb(v_line);
end;
$$;

revoke all on function public.pipe_endre_annet(uuid, text, text) from public, anon;
grant execute on function public.pipe_endre_annet(uuid, text, text) to authenticated;


-- ── 3. Anna vare ──
--
-- Linja får vara sitt namn, varenummer, eining og pris. Mengda står.
--
-- Lageret følgjer berre når ordren faktisk har trekt det (stock_drawn_at):
-- eit uttak alltid, ei bestilling først når ho er godkjend. Då går den gamle
-- vara tilbake på lageret og den nye blir trekt, og begge står i lagerloggen
-- med grunnen «retting». Ei annet-linje hadde inga vare, så der blir berre den
-- nye trekt.
--
-- Var linja ei annet-linje, er forslaget løyst: vara finst, og ho er knytt til
-- forslaget.

create or replace function public.pipe_bytt_vare(p_line_id uuid, p_pipe_type_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line public.pipe_order_lines;
  v_order public.pipe_orders;
  v_ny public.pipe_types;
  v_gamal_namn text;
  v_balance numeric;
  v_merknad text;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  select * into v_line from public.pipe_order_lines where id = p_line_id;
  if not found then
    raise exception 'Fant ikke linjen';
  end if;

  select * into v_order from public.pipe_orders where id = v_line.order_id for update;
  if v_order.invoice_id is not null then
    raise exception 'Uttaket er fakturert. Slett fakturagrunnlaget først.';
  end if;

  select * into v_ny from public.pipe_types where id = p_pipe_type_id;
  if not found then
    raise exception 'Fant ikke varen';
  end if;
  if v_line.pipe_type_id is not distinct from v_ny.id and not v_line.is_annet then
    raise exception 'Linjen har allerede denne varen';
  end if;

  v_gamal_namn := btrim(v_line.name || coalesce(' ' || v_line.dimension, ''));
  v_merknad := '#' || v_order.order_number || ': ' || v_gamal_namn || ' byttet til '
               || btrim(v_ny.name || coalesce(' ' || v_ny.dimension, ''));

  if v_order.stock_drawn_at is not null then
    -- Den gamle tilbake, om det var ei vare frå lageret
    if v_line.pipe_type_id is not null and not v_line.is_annet then
      update public.pipe_types set stock = stock + v_line.quantity
       where id = v_line.pipe_type_id
      returning stock into v_balance;
      if found then
        insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
        values (v_line.pipe_type_id, v_line.name, v_line.quantity, v_balance, 'retting', v_order.id, v_merknad);
      end if;
    end if;

    update public.pipe_types set stock = stock - v_line.quantity
     where id = v_ny.id
    returning stock into v_balance;
    insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
    values (v_ny.id, v_ny.name, -v_line.quantity, v_balance, 'retting', v_order.id, v_merknad);
  end if;

  update public.pipe_order_lines
     set pipe_type_id = v_ny.id,
         name = v_ny.name,
         dimension = v_ny.dimension,
         sku = v_ny.sku,
         unit = v_ny.unit,
         unit_price = v_ny.price,
         line_total = case when v_ny.price is null then null else round(v_ny.price * quantity, 2) end,
         is_annet = false
   where id = p_line_id
  returning * into v_line;

  update public.pipe_suggestions
     set status = 'opprettet',
         pipe_type_id = v_ny.id,
         handled_at = now(),
         handled_by = auth.uid()
   where order_line_id = p_line_id
     and status = 'ny';

  perform public.pipe_rekn_total(v_order.id);

  return to_jsonb(v_line);
end;
$$;

revoke all on function public.pipe_bytt_vare(uuid, uuid) from public, anon;
grant execute on function public.pipe_bytt_vare(uuid, uuid) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014120000_lagerprosjekt.sql
-- ══════════════════════════════════════════════════════════════════════

-- Kvar alt som blir teke ut, kjem frå: lagerprosjektet.
--
-- Rør som går ut av lageret – til ein kunde, til ein tilsett på ein jobb, eller
-- som ei bestilling – blir ført ut av prosjektet «Lagervarer Rør» (2014131) i
-- rekneskapen. Kontoret treng å sjå det på kvar ordre. Kunden skal ikkje: det
-- er eit internt prosjektnummer, og det står ingen stad kunden ser.
--
-- Prosjektet er ei innstilling, ikkje eit tal i koden: byter firmaet
-- lagerprosjekt, blir det endra éin stad. Ordren tek med seg det som galdt då
-- han blei send inn, slik at gamle uttak ikkje flyttar seg når innstillinga
-- blir endra.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

-- ── 1. Innstillinga ──

alter table public.pipe_settings add column if not exists stock_project_id uuid;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pipe_settings_stock_project_id_fkey') then
    alter table public.pipe_settings
      add constraint pipe_settings_stock_project_id_fkey
      foreign key (stock_project_id) references public.projects(id) on delete set null;
  end if;
end $$;

comment on column public.pipe_settings.stock_project_id is
  'Prosjektet alt som blir teke ut av lageret, kjem frå (Lagervarer Rør, 2014131). Berre for kontoret – ikkje med i pipe_public_settings.';

-- Første gong: prosjektet med nummer 2014131, om det er henta frå SmartDok.
-- Er innstillinga alt sett, blir ho ståande.
update public.pipe_settings
   set stock_project_id = (select id from public.projects where project_number = 2014131 limit 1)
 where stock_project_id is null;


-- ── 2. Ordren ──

alter table public.pipe_orders add column if not exists stock_project_id uuid;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pipe_orders_stock_project_id_fkey') then
    alter table public.pipe_orders
      add constraint pipe_orders_stock_project_id_fkey
      foreign key (stock_project_id) references public.projects(id) on delete set null;
  end if;
end $$;

comment on column public.pipe_orders.stock_project_id is
  'Lagerprosjektet varene kom frå, slik innstillinga var då ordren blei send inn. Berre for kontoret.';

/*
 * Set av ein trigger, ikkje av innsendingsfunksjonane.
 *
 * Det er tre av dei (uttak, bestilling, og den gamle signaturen ein eldre
 * klient kan treffe), og kvar av dei ville måtte hugse det. Ein trigger på
 * tabellen treffer alle, òg ein ny funksjon ingen har skrive enno.
 */
create or replace function public.pipe_orders_lagerprosjekt()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.stock_project_id is null then
    new.stock_project_id := (select stock_project_id from public.pipe_settings where id = 1);
  end if;
  return new;
end;
$$;

revoke all on function public.pipe_orders_lagerprosjekt() from public, anon, authenticated;

drop trigger if exists trg_pipe_orders_lagerprosjekt on public.pipe_orders;
create trigger trg_pipe_orders_lagerprosjekt
  before insert on public.pipe_orders
  for each row execute function public.pipe_orders_lagerprosjekt();

-- Dei som finst: same lager, så same prosjekt.
update public.pipe_orders
   set stock_project_id = (select stock_project_id from public.pipe_settings where id = 1)
 where stock_project_id is null;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014130000_sikring.sql
-- ══════════════════════════════════════════════════════════════════════

-- Sikring av uttak og fakturagrunnlag. Seks hol funne i revisjonen 14. oktober
-- 2026, alle små, alle der pengar eller lagertal kunne bli feil:
--
-- 1. Ein innlogga framand (sjølvregistrert, ingen rad i system_users) blei
--    rekna som tilsett: uttak utan e-post, rett inn i fakturagrunnlaget.
-- 2. Uttak utan innlogging hadde ingen tak i basen, og ingen lengdegrenser –
--    eit skript kunne tømme lagertala og fylle basen med «signaturar».
-- 3. Same uttak kunne bli registrert to gonger når svaret forsvann på veg
--    tilbake (dårleg dekning i lageret): dobbelt lagertrekk, dobbel faktura.
-- 4. Eit fakturert uttak kunne slettast. Røra gjekk tilbake på lageret, medan
--    fakturagrunnlaget stod att med den gamle summen.
-- 5. Eit fakturagrunnlag kunne lagast med linjer utan pris – og etterpå nekta
--    pipe_price_line å prise dei, fordi ordren var fakturert. Beløpet var tapt.
-- 6. «Avvist» på eit uttak gjorde ingenting med lageret, og uttaket kom med på
--    faktura likevel.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.


-- ── 3. Kvar innsending har ein referanse ──

alter table public.pipe_orders add column if not exists client_ref uuid;
create unique index if not exists idx_pipe_orders_client_ref on public.pipe_orders (client_ref) where client_ref is not null;

comment on column public.pipe_orders.client_ref is
  'Laga i nettlesaren per innsending. Kjem same referanse igjen, er det same uttak sendt på nytt – og svaret blir det første.';


-- ── 6. Eit uttak kan ikkje avvisast ──
--
-- Eit uttak er røyr som alt har forlate hylla. «Avvist» høyrer til
-- bestillingane, der lageret ikkje er trekt før kontoret godkjenner. Ingen
-- uttak i den levande basen har status avvist (sjekka 14.10.2026).

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pipe_orders_uttak_ikkje_avvist') then
    alter table public.pipe_orders
      add constraint pipe_orders_uttak_ikkje_avvist check (not (kind = 'uttak' and status = 'avvist'));
  end if;
end $$;


-- ── Kvitteringa for eit uttak ──
--
-- Éin stad, så eit uttak som blir sendt på nytt får nøyaktig same svar som
-- første gongen – og ikkje ei kvittering bygd på ein annan måte.

create or replace function public.pipe_uttak_svar(p_order_id uuid)
returns jsonb
language sql
stable
set search_path = public
as $$
  select jsonb_build_object(
    'id', o.id,
    'order_number', o.order_number,
    'created_at', o.created_at,
    'customer_name', o.customer_name,
    'company', o.company,
    'project', o.project,
    'comment', o.comment,
    'total', o.total,
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
               'name', l.name,
               'dimension', l.dimension,
               'sku', l.sku,
               'unit', l.unit,
               'quantity', l.quantity,
               'unit_price', l.unit_price,
               'line_total', l.line_total,
               'annet', l.is_annet
             ) order by l.sort_order)
        from public.pipe_order_lines l
       where l.order_id = o.id
    ), '[]'::jsonb)
  )
  from public.pipe_orders o
  where o.id = p_order_id
$$;

revoke all on function public.pipe_uttak_svar(uuid) from public, anon, authenticated;


-- ── 1, 2 og 3: Uttaket ──
--
-- Same reglar som 20261014100000_ansatt_rolle.sql, med fire endringar:
--   * «tilsett» tyder ei rolle i system_users, ikkje berre ei innlogging,
--   * kundar har tak per e-post og totalt, og lengdegrenser på kvart felt,
--   * signaturen må vere eit PNG-bilete av rimeleg storleik,
--   * p_client_ref gjer ei ny innsending av same uttak ufarleg.
-- Den gamle signaturen blir fjerna, elles ville PostgREST hatt to å velje
-- mellom. Den nye parameteren har standardverdi, så ein eldre klient treffer.

drop function if exists public.pipe_submit_order(text, jsonb, text, text, text, text, text, text, uuid);

create or replace function public.pipe_submit_order(
  p_customer_name text,
  p_lines jsonb,
  p_customer_phone text default null,
  p_customer_email text default null,
  p_company text default null,
  p_project text default null,
  p_comment text default null,
  p_signature text default null,
  p_project_id uuid default null,
  p_client_ref uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_line jsonb;
  v_type public.pipe_types;
  v_qty numeric;
  v_total numeric := 0;
  v_i integer := 0;
  v_name text;
  v_email text;
  -- Ei rolle, ikkje berre ei innlogging: sjølvregistrering er open, og ein
  -- framand med konto er ein kunde som alle andre.
  v_tilsett boolean := auth.uid() is not null and public.hm_rolle() is not null;
  v_balance numeric;
  v_project_id uuid;
  v_project text := nullif(btrim(coalesce(p_project, '')), '');
  v_phone text := nullif(btrim(coalesce(p_customer_phone, '')), '');
  v_company text := nullif(btrim(coalesce(p_company, '')), '');
  v_comment text := nullif(btrim(coalesce(p_comment, '')), '');
  v_signature text := nullif(p_signature, '');
  v_prosjekt public.projects;
  v_finst uuid;
begin
  -- Same uttak sendt på nytt: svaret frå første gong, ingenting nytt. Før alt
  -- anna, så ein ny freistnad ikkje tel mot taka eller blir stoppa av dei.
  -- Berre for den same avsendaren: ein referanse frå nokon andre gir ingenting.
  if p_client_ref is not null then
    select id into v_finst from public.pipe_orders
     where client_ref = p_client_ref
       and created_by is not distinct from (case when v_tilsett then auth.uid() end);
    if found then
      return public.pipe_uttak_svar(v_finst);
    end if;
    -- Referansen finst, men på nokon andre: aldri deira kvittering, og ikkje
    -- ein engelsk feil frå den unike indeksen.
    if exists (select 1 from public.pipe_orders where client_ref = p_client_ref) then
      raise exception 'Uttaket kunne ikke sendes. Last siden på nytt og prøv igjen.';
    end if;
  end if;

  if v_tilsett then
    -- Registrert på brukaren, uansett kva skjemaet sende.
    v_name := public.hm_mitt_namn();
    v_email := nullif(auth.jwt() ->> 'email', '');
  else
    v_name := nullif(btrim(coalesce(p_customer_name, '')), '');
    v_email := nullif(btrim(coalesce(p_customer_email, '')), '');
  end if;

  if v_name is null then
    raise exception 'Navn må fylles ut';
  end if;

  if v_tilsett then
    if p_project_id is not null then
      select * into v_prosjekt from public.projects where id = p_project_id;
      if not found or v_prosjekt.status <> 'aktiv' then
        raise exception 'Prosjektet finnes ikke eller er avsluttet. Velg et annet.';
      end if;
      v_project_id := v_prosjekt.id;
      v_project := public.pipe_prosjekttekst(v_prosjekt.project_number, v_prosjekt.name);
    elsif v_project is null then
      raise exception 'Velg hvilket prosjekt varene skal på';
    end if;
  elsif v_email is null then
    raise exception 'E-post må fylles ut. Har du ikke e-post, skriv «ingen».';
  end if;

  -- Lengdene. Skjemaet held seg langt innanfor; dette er for den som sender
  -- rett mot funksjonen.
  if length(v_name) > 100 then raise exception 'Navnet er for langt (høyst 100 tegn)'; end if;
  if length(coalesce(v_email, '')) > 254 then raise exception 'E-postadressen er for lang'; end if;
  if length(coalesce(v_phone, '')) > 30 then raise exception 'Telefonnummeret er for langt'; end if;
  if length(coalesce(v_company, '')) > 120 then raise exception 'Firmanavnet er for langt (høyst 120 tegn)'; end if;
  if length(coalesce(v_project, '')) > 200 then raise exception 'Prosjektet er for langt (høyst 200 tegn)'; end if;
  if length(coalesce(v_comment, '')) > 1000 then raise exception 'Kommentaren er for lang (høyst 1000 tegn)'; end if;
  -- Ein signatur er eit PNG frå teikneflata, ikkje kva som helst. 300 kB er
  -- rikeleg for ei strek-teikning og stoppar den som vil fylle basen.
  if v_signature is not null
     and (v_signature !~ '^data:image/png;base64,[A-Za-z0-9+/=]+$' or length(v_signature) > 300000) then
    raise exception 'Signaturen er ugyldig. Tøm feltet og skriv på nytt.';
  end if;

  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Handlekurven er tom';
  end if;
  if jsonb_array_length(p_lines) > 100 then
    raise exception 'For mange varelinjer';
  end if;
  if public.pipe_tal_annet(p_lines) > 10 then
    raise exception 'Høyst 10 «annet»-linjer per uttak';
  end if;

  /*
   * TAKA, berre for kundar. Ein tilsett er kjend og står ansvarleg for uttaka
   * sine; ein kunde utan innlogging kan vere eit skript.
   *
   * Låsen gjer at to innsendingar samstundes ikkje begge ser «9 av 10» og går
   * gjennom. Same mønster som bestillinga (20260924100100).
   */
  if not v_tilsett then
    perform pg_advisory_xact_lock(hashtext('pipe_submit_order'));
    if (select count(*) from public.pipe_orders
         where kind = 'uttak' and created_by is null and lower(customer_email) = lower(v_email)
           and lower(v_email) <> 'ingen'
           and created_at > now() - interval '1 hour') >= 10 then
      raise exception 'Du har sendt mange uttak den siste timen. Si fra til lageret, så hjelper vi deg.';
    end if;
    if (select count(*) from public.pipe_orders
         where kind = 'uttak' and created_by is null
           and created_at > now() - interval '1 hour') >= 60 then
      raise exception 'Det er sendt veldig mange uttak akkurat nå. Prøv igjen om litt, eller si fra til lageret.';
    end if;
  end if;

  insert into public.pipe_orders (
    customer_name, customer_phone, customer_email, company, project, project_id, comment, signature,
    created_by, client_ref
  ) values (
    v_name,
    v_phone,
    v_email,
    v_company,
    v_project,
    v_project_id,
    v_comment,
    v_signature,
    case when v_tilsett then auth.uid() end,
    p_client_ref
  )
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_i := v_i + 1;

    if v_line ? 'annet' then
      perform public.pipe_annet_linje(v_order.id, v_line, v_i, v_name);
      continue;
    end if;

    v_qty := round((v_line ->> 'quantity')::numeric, 2);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Ugyldig mengde på en av linjene';
    end if;
    if v_qty > 100000 then
      raise exception 'Mengden er urimelig stor';
    end if;

    select * into v_type from public.pipe_types where id = (v_line ->> 'pipe_type_id')::uuid;
    if not found then
      raise exception 'Ukjent rørtype i handlekurven';
    end if;
    if not v_type.active then
      raise exception 'Varen % er ikke tilgjengelig', v_type.name;
    end if;

    insert into public.pipe_order_lines (
      order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order
    ) values (
      v_order.id, v_type.id, v_type.name, v_type.dimension, v_type.sku, v_type.unit,
      v_qty, v_type.price,
      case when v_type.price is null then null else round(v_type.price * v_qty, 2) end,
      v_i
    );

    if v_type.price is not null then
      v_total := v_total + round(v_type.price * v_qty, 2);
    end if;

    -- Uttaket blir trekt frå med ein gong. Beholdninga får gå i minus:
    -- det er reell informasjon om at nokon har teke meir enn lageret viste.
    update public.pipe_types
      set stock = stock - v_qty
      where id = v_type.id
      returning stock into v_balance;

    insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
    values (v_type.id, v_type.name, -v_qty, v_balance, 'bestilling', v_order.id,
            'Bestilling #' || v_order.order_number);
  end loop;

  update public.pipe_orders set total = v_total where id = v_order.id;

  return public.pipe_uttak_svar(v_order.id);
end;
$$;

revoke all on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text, uuid, uuid) from public;
grant execute on function public.pipe_submit_order(text, jsonb, text, text, text, text, text, text, uuid, uuid) to anon, authenticated;


-- ── 4. Eit fakturert uttak kan ikkje slettast ──
--
-- Resten av kroppen er som i 20260924100000.

create or replace function public.pipe_delete_order(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line record;
  v_balance numeric;
  v_number bigint;
  v_drawn timestamptz;
  v_invoice uuid;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  select order_number, stock_drawn_at, invoice_id into v_number, v_drawn, v_invoice
    from public.pipe_orders where id = p_order_id
     for update;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;
  if v_invoice is not null then
    raise exception 'Bestillingen er fakturert. Slett fakturagrunnlaget først.';
  end if;

  if v_drawn is not null then
    for v_line in
      select pipe_type_id, name, quantity from public.pipe_order_lines where order_id = p_order_id
    loop
      if v_line.pipe_type_id is not null then
        update public.pipe_types set stock = stock + v_line.quantity
          where id = v_line.pipe_type_id
          returning stock into v_balance;

        insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note, created_by)
        values (v_line.pipe_type_id, v_line.name, v_line.quantity, v_balance, 'sletting',
                'Slettet bestilling #' || v_number, auth.uid());
      end if;
    end loop;
  end if;

  delete from public.pipe_orders where id = p_order_id;
end;
$$;

revoke all on function public.pipe_delete_order(uuid) from public, anon;
grant execute on function public.pipe_delete_order(uuid) to authenticated;


-- ── 5 og 6. Fakturagrunnlaget ──
--
-- Som i 20260924100000, pluss to sperrer: ingen linjer utan pris, og ingen
-- avviste ordrar. Ei linje utan pris kan prisast i Bestillinger så lenge ordren
-- ikkje er fakturert – etterpå er det for seint, så sperra må stå her.

create or replace function public.pipe_create_invoice(
  p_customer_name text,
  p_period_from date,
  p_period_to date,
  p_order_ids uuid[],
  p_total numeric,
  p_note text default null
)
returns public.pipe_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invoice public.pipe_invoices;
  v_already int;
  v_finnes int;
  v_ikkje_trekt int;
  v_avvist int;
  v_utan_pris int;
  v_sum numeric;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_order_ids is null or array_length(p_order_ids, 1) is null then
    raise exception 'Ingen bestillinger valgt';
  end if;
  if p_period_from is null or p_period_to is null then
    raise exception 'Både fra- og til-dato må fylles ut';
  end if;

  perform 1 from public.pipe_orders where id = any(p_order_ids) order by id for update;

  select count(*) into v_finnes from public.pipe_orders where id = any(p_order_ids);
  if v_finnes <> array_length(p_order_ids, 1) then
    raise exception 'Fant ikke alle bestillingene. Last siden på nytt.';
  end if;

  select count(*) into v_already
    from public.pipe_orders
   where id = any(p_order_ids) and invoice_id is not null;
  if v_already > 0 then
    raise exception '% av bestillingene er allerede fakturert', v_already;
  end if;

  select count(*) into v_ikkje_trekt
    from public.pipe_orders
   where id = any(p_order_ids) and stock_drawn_at is null;
  if v_ikkje_trekt > 0 then
    raise exception '% av bestillingene er ikke godkjent', v_ikkje_trekt;
  end if;

  select count(*) into v_avvist
    from public.pipe_orders
   where id = any(p_order_ids) and status = 'avvist';
  if v_avvist > 0 then
    raise exception '% av bestillingene er avvist', v_avvist;
  end if;

  select count(*) into v_utan_pris
    from public.pipe_order_lines
   where order_id = any(p_order_ids) and (unit_price is null or line_total is null);
  if v_utan_pris > 0 then
    raise exception '% linjer mangler pris. Sett prisen i Bestillinger før grunnlaget lages – etterpå er det for sent.', v_utan_pris;
  end if;

  select coalesce(sum(total), 0) into v_sum
    from public.pipe_orders where id = any(p_order_ids);

  insert into public.pipe_invoices (customer_name, period_from, period_to, total, note)
  values (p_customer_name, p_period_from, p_period_to, v_sum, p_note)
  returning * into v_invoice;

  update public.pipe_orders
     set invoice_id = v_invoice.id
   where id = any(p_order_ids);

  return v_invoice;
end;
$$;

revoke all on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) from public, anon;
grant execute on function public.pipe_create_invoice(text, date, date, uuid[], numeric, text) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014140000_rydding.sql
-- ══════════════════════════════════════════════════════════════════════

-- Persondata blir ikkje liggjande for alltid.
--
-- Personvernerklæringa lova at det som ikkje blir fakturert, blir sletta «når
-- det ikkje lenger har noko formål». Ingen kode gjorde det. Avviste
-- bestillingar, gamle uttak og signaturar låg att på ubestemt tid – og namnet
-- til kunden overlevde i forslaga etter at ordren var sletta.
--
-- Fristane står samla i pipe_rydd_persondata(), og erklæringa på /personvern
-- seier det same. Endrar du ein frist her, endrar du teksten der.
--
--   Avvist bestilling           slettast etter 90 dagar (aldri trekt lager)
--   Ufakturert ordre            anonymiserast etter 2 år
--   Fakturert ordre             anonymiserast etter 6 år (bokføringslova:
--                               5 år etter utgangen av rekneskapsåret)
--   Forslag                     namnet fjerna når ordren er sletta, og etter 1 år
--
-- Anonymisert tyder: namn, telefon, e-post, signatur, kommentar og adresse er
-- borte. Kva som blei teke ut, når og til kva pris står – det er lagertal og
-- rekneskap, ikkje personopplysningar.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

-- ── Forslaget mister namnet når ordren blir sletta ──
--
-- Forslaget overlever ordren med vilje: det er tilbakemeldinga som er verdien.
-- Namnet på den som sende det, er ikkje det.

create or replace function public.pipe_orders_glem_forslag()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.pipe_suggestions set submitted_by = null where order_id = old.id;
  return old;
end;
$$;

revoke all on function public.pipe_orders_glem_forslag() from public, anon, authenticated;

drop trigger if exists trg_pipe_orders_glem_forslag on public.pipe_orders;
create trigger trg_pipe_orders_glem_forslag
  before delete on public.pipe_orders
  for each row execute function public.pipe_orders_glem_forslag();


-- ── Ryddinga ──

create or replace function public.pipe_rydd_persondata()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_avvist int;
  v_anonym int;
  v_forslag int;
  v_epostlogg int;
begin
  -- 1. Avviste bestillingar etter 90 dagar. Dei har aldri trekt lageret
  --    (pipe_orders_bestilling_lager), så ingenting i lagerloggen peikar på dei.
  delete from public.pipe_orders
   where kind = 'bestilling' and status = 'avvist' and invoice_id is null
     and coalesce(handled_at, created_at) < now() - interval '90 days';
  get diagnostics v_avvist = row_count;

  -- 2 og 3. Anonymiser: ufakturerte etter 2 år, fakturerte etter 6.
  --    E-posten på ei bestilling kan ikkje vere tom (pipe_orders_bestilling_felt).
  update public.pipe_orders o
     set customer_name = 'Anonymisert',
         customer_phone = null,
         customer_email = case when o.kind = 'bestilling' then 'anonymisert' else null end,
         company = null,
         org_number = null,
         billing_address = null,
         signature = null,
         comment = null,
         customer_message = null
   where o.customer_name <> 'Anonymisert'
     and (
       (o.invoice_id is null and o.created_at < now() - interval '2 years')
       or (o.invoice_id is not null and o.created_at < now() - interval '6 years')
     );
  get diagnostics v_anonym = row_count;

  -- Fakturagrunnlag etter 6 år: kundenamnet kan vere ein privatperson.
  update public.pipe_invoices
     set customer_name = 'Anonymisert', note = null
   where customer_name <> 'Anonymisert' and created_at < now() - interval '6 years';

  -- E-postloggen har mottakaradressa. Han trengst berre medan e-postane blir sende.
  delete from public.pipe_order_emails
   where claimed_at < now() - interval '1 year';
  get diagnostics v_epostlogg = row_count;

  -- 4. Forslag: namnet er borte etter eitt år, behandla eller ikkje.
  update public.pipe_suggestions
     set submitted_by = null
   where submitted_by is not null and created_at < now() - interval '1 year';
  get diagnostics v_forslag = row_count;

  return jsonb_build_object(
    'avviste_bestillinger_slettet', v_avvist,
    'ordrer_anonymisert', v_anonym,
    'epostlogg_slettet', v_epostlogg,
    'forslag_uten_navn', v_forslag
  );
end;
$$;

-- Berre for jobben i basen. Ingen i appen skal kunne setje ho i gang.
revoke all on function public.pipe_rydd_persondata() from public, anon, authenticated;


-- ── Kvar natt kl. 03.15 ──
--
-- pg_cron finst i Supabase, men ikkje i testbasen (PGlite). Utan han står
-- funksjonen klar, og ein kan køyre ho for hand.

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('rorlager-rydd-persondata', '15 3 * * *', 'select public.pipe_rydd_persondata()');
  else
    raise notice 'pg_cron er ikke installert – pipe_rydd_persondata() kjøres ikke automatisk.';
  end if;
exception
  when insufficient_privilege or undefined_function or invalid_schema_name then
    raise warning 'Fikk ikke satt opp nattlig rydding (%). Slå på pg_cron under Database → Extensions og kjør setup på nytt.', sqlerrm;
end $$;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014150000_endre_mengde.sql
-- ══════════════════════════════════════════════════════════════════════

-- Kontoret rettar mengda på ei linje: 60 m der det skulle stått 6 m.
--
-- Den vanlegaste feilen på lageret, og den einaste retten var å slette heile
-- uttaket og registrere det på nytt. Same mønster som pipe_bytt_vare
-- (20261014110000): lageret får differansen, med grunnen «retting» i
-- lagerloggen, linja og summen blir rekna på nytt, og eit fakturert uttak blir
-- ikkje rørt.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

create or replace function public.pipe_endre_mengde(p_line_id uuid, p_quantity numeric)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line public.pipe_order_lines;
  v_order public.pipe_orders;
  v_qty numeric := round(p_quantity, 2);
  v_diff numeric;
  v_balance numeric;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if v_qty is null or v_qty <= 0 then
    raise exception 'Skriv en mengde over null. Skal linjen bort, slett uttaket.';
  end if;
  if v_qty > 100000 then
    raise exception 'Mengden er urimelig stor';
  end if;

  select * into v_line from public.pipe_order_lines where id = p_line_id;
  if not found then
    raise exception 'Fant ikke linjen';
  end if;

  select * into v_order from public.pipe_orders where id = v_line.order_id for update;
  if v_order.invoice_id is not null then
    raise exception 'Uttaket er fakturert. Slett fakturagrunnlaget først.';
  end if;

  v_diff := v_qty - v_line.quantity;
  if v_diff = 0 then
    return to_jsonb(v_line);
  end if;

  -- Lageret følgjer berre når ordren har trekt det, og berre for ei vare frå
  -- lageret – ei annet-linje har inga beholdning.
  if v_order.stock_drawn_at is not null and v_line.pipe_type_id is not null and not v_line.is_annet then
    update public.pipe_types set stock = stock - v_diff
     where id = v_line.pipe_type_id
    returning stock into v_balance;
    if found then
      insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
      values (v_line.pipe_type_id, v_line.name, -v_diff, v_balance, 'retting', v_order.id,
              '#' || v_order.order_number || ': mengde ' || trim(to_char(v_line.quantity, 'FM999999990.##'))
              || ' → ' || trim(to_char(v_qty, 'FM999999990.##')) || ' ' || v_line.unit);
    end if;
  end if;

  update public.pipe_order_lines
     set quantity = v_qty,
         line_total = case when unit_price is null then null else round(unit_price * v_qty, 2) end
   where id = p_line_id
  returning * into v_line;

  update public.pipe_suggestions set quantity = v_qty where order_line_id = p_line_id;

  perform public.pipe_rekn_total(v_order.id);

  return to_jsonb(v_line);
end;
$$;

revoke all on function public.pipe_endre_mengde(uuid, numeric) from public, anon;
grant execute on function public.pipe_endre_mengde(uuid, numeric) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014160000_forbruk.sql
-- ══════════════════════════════════════════════════════════════════════

-- Forbruk per prosjekt: kva som er teke frå lageret til kvar jobb, og kva det
-- kosta.
--
-- To delar:
--
-- 1. Kostprisen på kvar uttakslinje, slik han var då røret gjekk ut av hylla.
--    Kostprisen på vara blir endra kvar gong det kjem ny prisliste frå Dahl;
--    utan ein kopi på linja ville etterkalkylen for ein jobb i fjor endra seg
--    med prislista i år. Ein trigger set han – same grunn som lagerprosjektet
--    (20261014120000): alle innsendingsvegane får det utan å hugse det.
--
-- 2. pipe_prosjekt_uttak(): uttaka på eitt prosjekt for dei som er med på det,
--    utan prisar. Byggjeplassen ser då kva som er henta frå lageret til jobben,
--    utan å få lese pipe_orders, som er kontoret sitt.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

-- ── 1. Kostprisen på linja ──

alter table public.pipe_order_lines add column if not exists unit_cost numeric;

comment on column public.pipe_order_lines.unit_cost is
  'Kostprisen på vara då linja blei skriven (eller fekk ny vare). Berre for kontoret – aldri i kvitteringa.';

create or replace function public.pipe_order_lines_kostpris()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.pipe_type_id is null then
    new.unit_cost := null;
  elsif tg_op = 'INSERT' or new.pipe_type_id is distinct from old.pipe_type_id then
    new.unit_cost := (select cost_price from public.pipe_types where id = new.pipe_type_id);
  end if;
  return new;
end;
$$;

revoke all on function public.pipe_order_lines_kostpris() from public, anon, authenticated;

drop trigger if exists trg_pipe_order_lines_kostpris on public.pipe_order_lines;
create trigger trg_pipe_order_lines_kostpris
  before insert or update of pipe_type_id on public.pipe_order_lines
  for each row execute function public.pipe_order_lines_kostpris();

-- Dei som finst: beste anslag er kostprisen i dag.
update public.pipe_order_lines l
   set unit_cost = t.cost_price
  from public.pipe_types t
 where l.pipe_type_id = t.id and l.unit_cost is null and t.cost_price is not null;


-- ── 2. Byggjeplassen ser uttaka til jobben sin ──

create or replace function public.pipe_prosjekt_uttak(p_project_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when not public.hm_er_prosjektmedlem(p_project_id) then '[]'::jsonb else coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', o.id,
             'order_number', o.order_number,
             'created_at', o.created_at,
             'tatt_ut_av', o.customer_name,
             'linjer', coalesce((
               select jsonb_agg(jsonb_build_object(
                        'name', l.name, 'dimension', l.dimension, 'quantity', l.quantity, 'unit', l.unit
                      ) order by l.sort_order)
                 from public.pipe_order_lines l where l.order_id = o.id
             ), '[]'::jsonb)
           ) order by o.created_at desc)
      from public.pipe_orders o
     where o.project_id = p_project_id and o.kind = 'uttak'
  ), '[]'::jsonb) end
$$;

revoke all on function public.pipe_prosjekt_uttak(uuid) from public, anon;
grant execute on function public.pipe_prosjekt_uttak(uuid) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014170000_retur.sql
-- ══════════════════════════════════════════════════════════════════════

-- Retur til lager, knytt til uttaket.
--
-- Overskotsrør kjem tilbake frå plassen. Før fanst berre manuell justering av
-- beholdninga, og kunden betalte for røra likevel.
--
-- Korleis returen blir ført, avheng av om uttaket er fakturert:
--
--   Ikkje fakturert  Linja blir mindre (eller borte), røra går tilbake på
--                    lageret, og summen blir rekna på nytt.
--   Fakturert        Grunnlaget er sendt og skal ikkje endre seg. Det blir
--                    laga ein returordre med negativ sum på same kunde eller
--                    jobb, og han kjem med som kreditering på neste
--                    fakturagrunnlag. Røra går tilbake på lageret med ein gong.
--
-- Returordren er kind = 'uttak' med retur_av sett, ikkje ein ny kind: regelen
-- pipe_orders_kind_check blir lagd på nytt kvar gong setup blir limt inn, med
-- berre 'uttak' og 'bestilling', og ville då velta på den første returen.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

alter table public.pipe_orders add column if not exists retur_av uuid;
alter table public.pipe_order_lines add column if not exists retur_av_linje uuid;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pipe_orders_retur_av_fkey') then
    alter table public.pipe_orders
      add constraint pipe_orders_retur_av_fkey foreign key (retur_av) references public.pipe_orders(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'pipe_order_lines_retur_av_linje_fkey') then
    alter table public.pipe_order_lines
      add constraint pipe_order_lines_retur_av_linje_fkey foreign key (retur_av_linje) references public.pipe_order_lines(id) on delete set null;
  end if;
end $$;

create index if not exists idx_pipe_orders_retur_av on public.pipe_orders (retur_av) where retur_av is not null;
create index if not exists idx_pipe_order_lines_retur_av_linje on public.pipe_order_lines (retur_av_linje) where retur_av_linje is not null;

comment on column public.pipe_orders.retur_av is 'Uttaket denne returen krediterer. Null for alt anna enn returordrar.';
comment on column public.pipe_order_lines.retur_av_linje is 'Linja denne returlinja krediterer.';


-- ── Ei returlinje blir ikkje retta ──
--
-- pipe_endre_mengde og pipe_bytt_vare reknar lageret som om linja er eit
-- uttak. På ei returlinje ville dei trekt lageret feil veg. Ein trigger stoppar
-- det for alle, også funksjonar som kjem seinare. Pris kan framleis setjast.

create or replace function public.pipe_order_lines_retur_last()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if exists (select 1 from public.pipe_orders where id = new.order_id and retur_av is not null) then
    raise exception 'En returlinje kan ikke endres. Slett returen og registrer den på nytt.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_pipe_order_lines_retur_last on public.pipe_order_lines;
create trigger trg_pipe_order_lines_retur_last
  before update of quantity, pipe_type_id on public.pipe_order_lines
  for each row execute function public.pipe_order_lines_retur_last();


-- ── Returen ──

create or replace function public.pipe_retur(p_line_id uuid, p_quantity numeric, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line public.pipe_order_lines;
  v_order public.pipe_orders;
  v_retur public.pipe_orders;
  v_qty numeric := round(p_quantity, 2);
  v_kreditert numeric;
  v_igjen numeric;
  v_balance numeric;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fraLager boolean;
  v_merknad text;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if length(coalesce(v_note, '')) > 300 then
    raise exception 'Merknaden er for lang (høyst 300 tegn)';
  end if;

  select * into v_line from public.pipe_order_lines where id = p_line_id;
  if not found then
    raise exception 'Fant ikke linjen';
  end if;
  select * into v_order from public.pipe_orders where id = v_line.order_id for update;

  if v_order.retur_av is not null then
    raise exception 'Dette er en retur. Den kan ikke returneres.';
  end if;
  if v_order.stock_drawn_at is null then
    raise exception 'Lageret er ikke trukket for denne bestillingen. Endre mengden i stedet.';
  end if;

  select coalesce(sum(quantity), 0) into v_kreditert
    from public.pipe_order_lines where retur_av_linje = v_line.id;
  v_igjen := v_line.quantity - v_kreditert;

  if v_qty is null or v_qty <= 0 then
    raise exception 'Skriv hvor mye som kommer tilbake';
  end if;
  if v_qty > v_igjen then
    raise exception 'Det kan returneres høyst % % av denne linjen', trim(to_char(v_igjen, 'FM999999990.##')), v_line.unit;
  end if;

  v_fraLager := v_line.pipe_type_id is not null and not v_line.is_annet;
  v_merknad := '#' || v_order.order_number || ': retur ' || trim(to_char(v_qty, 'FM999999990.##')) || ' ' || v_line.unit
               || coalesce(' – ' || v_note, '');

  -- Røra tilbake på lageret, uansett korleis returen blir ført
  if v_fraLager then
    update public.pipe_types set stock = stock + v_qty where id = v_line.pipe_type_id returning stock into v_balance;
    if found then
      insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, order_id, note)
      values (v_line.pipe_type_id, v_line.name, v_qty, v_balance, 'retur', v_order.id, v_merknad);
    end if;
  end if;

  -- Ikkje fakturert, og ingen kreditering frå før: rett på linja
  if v_order.invoice_id is null and v_kreditert = 0 then
    if v_qty = v_line.quantity then
      delete from public.pipe_order_lines where id = v_line.id;
    else
      update public.pipe_order_lines
         set quantity = quantity - v_qty,
             line_total = case when unit_price is null then null else round(unit_price * (quantity - v_qty), 2) end
       where id = v_line.id;
    end if;
    perform public.pipe_rekn_total(v_order.id);
    if v_note is not null then
      update public.pipe_orders
         set admin_note = btrim(coalesce(admin_note || E'\n', '') || 'Retur: ' || v_merknad)
       where id = v_order.id;
    end if;
    return jsonb_build_object('fort', 'redusert', 'order_id', v_order.id);
  end if;

  -- Fakturert: ein returordre på same kunde. Er det alt ein open retur for
  -- dette uttaket, kjem linja på han, så kunden får éi kreditering og ikkje fem.
  select * into v_retur from public.pipe_orders
   where retur_av = v_order.id and invoice_id is null
   order by created_at desc limit 1
   for update;

  if not found then
    insert into public.pipe_orders (
      kind, status, stock_drawn_at, customer_type, customer_name, customer_phone, customer_email,
      company, org_number, billing_address, pickup_date, pickup_now, project, project_id, created_by,
      comment, retur_av
    ) values (
      v_order.kind,
      case when v_order.kind = 'bestilling' then 'levert' else 'ny' end,
      now(), v_order.customer_type, v_order.customer_name, v_order.customer_phone, v_order.customer_email,
      v_order.company, v_order.org_number, v_order.billing_address, v_order.pickup_date, v_order.pickup_now,
      v_order.project, v_order.project_id, v_order.created_by,
      'Retur av #' || v_order.order_number, v_order.id
    )
    returning * into v_retur;
  end if;

  insert into public.pipe_order_lines (
    order_id, pipe_type_id, name, dimension, sku, unit, quantity, unit_price, line_total, sort_order, is_annet, retur_av_linje
  ) values (
    v_retur.id, v_line.pipe_type_id, v_line.name, v_line.dimension, v_line.sku, v_line.unit, v_qty,
    case when v_line.unit_price is null then null else -v_line.unit_price end,
    case when v_line.unit_price is null then null else -round(v_line.unit_price * v_qty, 2) end,
    (select coalesce(max(sort_order), 0) + 1 from public.pipe_order_lines where order_id = v_retur.id),
    v_line.is_annet, v_line.id
  );

  perform public.pipe_rekn_total(v_retur.id);
  if v_note is not null then
    update public.pipe_orders
       set admin_note = btrim(coalesce(admin_note || E'\n', '') || v_merknad)
     where id = v_retur.id;
  end if;

  return jsonb_build_object('fort', 'kreditert', 'order_id', v_retur.id, 'order_number', v_retur.order_number);
end;
$$;

revoke all on function public.pipe_retur(uuid, numeric, text) from public, anon;
grant execute on function public.pipe_retur(uuid, numeric, text) to authenticated;


-- ── Sletting av ein retur tek røra ut att ──
--
-- Som i 20261014130000_sikring.sql, pluss éin ting: ein returordre la røra
-- TILBAKE på lageret, så å slette han må trekkje dei ut att – ikkje leggje dei
-- til ein gong til.

create or replace function public.pipe_delete_order(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line record;
  v_balance numeric;
  v_number bigint;
  v_drawn timestamptz;
  v_invoice uuid;
  v_retur uuid;
  v_forteikn numeric;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  select order_number, stock_drawn_at, invoice_id, retur_av into v_number, v_drawn, v_invoice, v_retur
    from public.pipe_orders where id = p_order_id
     for update;
  if not found then
    raise exception 'Fant ikke bestillingen';
  end if;
  if v_invoice is not null then
    raise exception 'Bestillingen er fakturert. Slett fakturagrunnlaget først.';
  end if;

  -- Eit uttak blir lagt tilbake (+), ein retur blir teken ut att (−)
  v_forteikn := case when v_retur is null then 1 else -1 end;

  if v_drawn is not null then
    for v_line in
      select pipe_type_id, name, quantity, is_annet from public.pipe_order_lines where order_id = p_order_id
    loop
      if v_line.pipe_type_id is not null and not v_line.is_annet then
        update public.pipe_types set stock = stock + v_forteikn * v_line.quantity
          where id = v_line.pipe_type_id
          returning stock into v_balance;

        insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note, created_by)
        values (v_line.pipe_type_id, v_line.name, v_forteikn * v_line.quantity, v_balance, 'sletting',
                case when v_retur is null then 'Slettet bestilling #' else 'Slettet retur #' end || v_number, auth.uid());
      end if;
    end loop;
  end if;

  delete from public.pipe_orders where id = p_order_id;
end;
$$;

revoke all on function public.pipe_delete_order(uuid) from public, anon;
grant execute on function public.pipe_delete_order(uuid) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014180000_innkjop.sql
-- ══════════════════════════════════════════════════════════════════════

-- Innkjøpsforslag: kva som må bestillast hos Dahl, og kor mykje.
--
-- Forbruket per vare er det som har gått ut av lageret dei siste N dagane, med
-- returar og retting trekt frå – netto. Rekna her og ikkje i nettlesaren:
-- lagerloggen kan ha titusenvis av rader, og svaret er éi rad per vare.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

create or replace function public.pipe_forbruk_per_vare(p_dagar integer default 90)
returns table (pipe_type_id uuid, forbruk numeric)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_dagar is null or p_dagar < 1 or p_dagar > 730 then
    raise exception 'Velg mellom 1 og 730 dager';
  end if;

  -- Ut av lageret: uttak og godkjende bestillingar ('bestilling'), uttak i
  -- panelet ('uttak'), retting av uttak ('retting'). Tilbake: 'retur', og
  -- 'sletting' av ein ordre. Påfyll og opptelling er ikkje forbruk.
  return query
    select l.pipe_type_id, -sum(l.change)
      from public.pipe_stock_log l
     where l.pipe_type_id is not null
       and l.created_at > now() - make_interval(days => p_dagar)
       and l.reason in ('bestilling', 'uttak', 'retting', 'retur', 'sletting')
     group by l.pipe_type_id
    having -sum(l.change) > 0;
end;
$$;

revoke all on function public.pipe_forbruk_per_vare(integer) from public, anon;
grant execute on function public.pipe_forbruk_per_vare(integer) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014190000_revisjon.sql
-- ══════════════════════════════════════════════════════════════════════

-- Revisjonsspor: kven endra kva, og når.
--
-- Prisar, påslag, rettingar av uttak, slettingar og tilgangar kunne endrast
-- utan at det stod nokon stad. Lagerloggen fortel om beholdninga; dette fortel
-- om resten. Same tabell gir prishistorikken per vare.
--
-- Triggerar skriv, ikkje appen: ein endring som går utanom panelet – SQL
-- Editor, eit skript, ein ny funksjon – blir òg med. Kunden sine
-- personopplysningar er ikkje blant felta som blir loggførte.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

create table if not exists public.pipe_revisjon (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  created_by_name text,
  tabell text not null,
  rad_id text,
  -- Kva det gjeld, lesbart: «PVC 110 mm», «#1042», «ola@hauge.no»
  kva text,
  handling text not null check (handling in ('ny', 'endret', 'slettet')),
  -- endret: { felt: { fra, til } }. ny/slettet: { felt: verdi }
  endringar jsonb not null default '{}'::jsonb
);

create index if not exists idx_pipe_revisjon_tid on public.pipe_revisjon (created_at desc);
create index if not exists idx_pipe_revisjon_rad on public.pipe_revisjon (tabell, rad_id, created_at desc);

alter table public.pipe_revisjon enable row level security;

drop policy if exists "pipe_revisjon les" on public.pipe_revisjon;
create policy "pipe_revisjon les" on public.pipe_revisjon
  for select to authenticated using (public.hm_er_kontor());

-- Berre lesing. Ingen kan skrive, endre eller slette i sporet frå appen –
-- eit revisjonsspor ein kan rette i, er ikkje eit spor.
revoke all on public.pipe_revisjon from public, anon, authenticated;
grant select on public.pipe_revisjon to authenticated;


/*
 * Den same triggeren for alle tabellane.
 *
 *   tg_argv[0]  felta som blir følgde, kommaskilde
 *   tg_argv[1]  felta som seier kva rada er (namn, nummer), kommaskilde
 *
 * Ved endring blir berre felt som faktisk er endra, skrivne. Blir ingen av
 * dei endra (til dømes berre beholdninga), blir det ingen rad.
 */
create or replace function public.pipe_revisjon_logg()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_felt text[] := string_to_array(tg_argv[0], ',');
  v_namn text[] := string_to_array(coalesce(nullif(tg_argv[1], ''), 'id'), ',');
  v_gamal jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_ny jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_rad jsonb := coalesce(v_ny, v_gamal);
  v_endring jsonb := '{}'::jsonb;
  v_kva text;
  f text;
begin
  if tg_op = 'UPDATE' then
    foreach f in array v_felt loop
      if (v_gamal -> f) is distinct from (v_ny -> f) then
        v_endring := v_endring || jsonb_build_object(f, jsonb_build_object('fra', v_gamal -> f, 'til', v_ny -> f));
      end if;
    end loop;
    if v_endring = '{}'::jsonb then
      return new;
    end if;
  else
    foreach f in array v_felt loop
      v_endring := v_endring || jsonb_build_object(f, v_rad -> f);
    end loop;
  end if;

  select string_agg(v_rad ->> n, ' ') into v_kva
    from unnest(v_namn) as n
   where nullif(v_rad ->> n, '') is not null;

  insert into public.pipe_revisjon (created_by_name, tabell, rad_id, kva, handling, endringar)
  values (
    coalesce(public.hm_mitt_namn(), 'System'),
    tg_table_name,
    v_rad ->> 'id',
    v_kva,
    case tg_op when 'INSERT' then 'ny' when 'UPDATE' then 'endret' else 'slettet' end,
    v_endring
  );

  return coalesce(new, old);
end;
$$;

revoke all on function public.pipe_revisjon_logg() from public, anon, authenticated;


-- Varene: pris, kostpris, namn og om dei er aktive. Ikkje beholdninga – det er
-- lagerloggen si.
drop trigger if exists trg_revisjon_pipe_types on public.pipe_types;
create trigger trg_revisjon_pipe_types
  after insert or update or delete on public.pipe_types
  for each row execute function public.pipe_revisjon_logg(
    'name,dimension,sku,price,cost_price,active,low_stock_threshold,category_id,qr_slug', 'name,dimension');

-- Innstillingane, med påslaget
drop trigger if exists trg_revisjon_pipe_settings on public.pipe_settings;
create trigger trg_revisjon_pipe_settings
  after update on public.pipe_settings
  for each row execute function public.pipe_revisjon_logg(
    'company_name,org_number,address,phone,email,show_prices,require_phone,require_signature,vat_rate,markup_percent,accept_orders,order_email,payment_terms_days,stock_project_id', 'company_name');

-- Ordrar: prosjekt, status, faktura og sletting. Ikkje oppretting (ordren er
-- sitt eige spor) og ikkje summen (han følgjer linjene, som blir følgde under).
drop trigger if exists trg_revisjon_pipe_orders on public.pipe_orders;
create trigger trg_revisjon_pipe_orders
  after update or delete on public.pipe_orders
  for each row execute function public.pipe_revisjon_logg('order_number,status,project,project_id,invoice_id', 'order_number');

-- Linjene: mengd, vare og pris – det rettingane, returane og prisinga gjer
drop trigger if exists trg_revisjon_pipe_order_lines on public.pipe_order_lines;
create trigger trg_revisjon_pipe_order_lines
  after update or delete on public.pipe_order_lines
  for each row execute function public.pipe_revisjon_logg('order_id,name,quantity,pipe_type_id,unit_price', 'name,dimension');

-- Fakturagrunnlag: laga og sletta
drop trigger if exists trg_revisjon_pipe_invoices on public.pipe_invoices;
create trigger trg_revisjon_pipe_invoices
  after insert or delete on public.pipe_invoices
  for each row execute function public.pipe_revisjon_logg('invoice_number,total,period_from,period_to', 'invoice_number');

-- Tilgang: kven fekk kva rolle, og av kven
drop trigger if exists trg_revisjon_system_users on public.system_users;
create trigger trg_revisjon_system_users
  after insert or update or delete on public.system_users
  for each row execute function public.pipe_revisjon_logg('email,full_name,role', 'email');


-- Sporet blir ikkje liggjande for alltid: seks år, same som rekneskapen.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('rorlager-rydd-revisjon', '30 3 * * *',
      $job$delete from public.pipe_revisjon where created_at < now() - interval '6 years'$job$);
  end if;
exception
  when insufficient_privilege or undefined_function or invalid_schema_name then
    raise warning 'Fikk ikke satt opp rydding av revisjonssporet (%).', sqlerrm;
end $$;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014200000_ean.sql
-- ══════════════════════════════════════════════════════════════════════

-- Strekkoden frå produsenten (EAN/GTIN) på vara, så skannaren kjenner att
-- emballasjen og ikkje berre QR-koden på hylla.
--
-- Oppslaget går gjennom ein funksjon, ikkje gjennom pipe_catalog: visninga
-- listar kolonnane sine, og ei ny kolonne der ville velta den gamle
-- migrasjonen neste gong setup blir limt inn (create or replace view kan ikkje
-- miste kolonner). Funksjonen gir berre QR-koden til vara, og kundesida hentar
-- resten som før.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

alter table public.pipe_types add column if not exists ean text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pipe_types_ean_check') then
    alter table public.pipe_types add constraint pipe_types_ean_check check (ean is null or ean ~ '^[0-9]{8,14}$');
  end if;
end $$;

create unique index if not exists idx_pipe_types_ean on public.pipe_types (ean) where ean is not null;

comment on column public.pipe_types.ean is 'Strekkoden frå produsenten (EAN/GTIN, 8–14 siffer). Skannaren slår opp på han.';

create or replace function public.pipe_finn_ean(p_ean text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select qr_slug from public.pipe_types
   where ean = btrim(p_ean) and active
   limit 1
$$;

revoke all on function public.pipe_finn_ean(text) from public;
grant execute on function public.pipe_finn_ean(text) to anon, authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014210000_inventur.sql
-- ══════════════════════════════════════════════════════════════════════

-- Inventur: tel heile lageret, sjå avvika, lagre alt på ein gong.
--
-- «Tell opp» fanst berre for éi vare om gongen. Ei inventur er mange teljingar
-- som høyrer saman: anten står alle, eller ingen – ein halvlagra inventur der
-- nett forsvann på hylle C, er verre enn ingen.
--
-- Beholdninga blir sett til det som er telt, og differansen blir logga som
-- «opptelling», same grunn som «Tell opp». Varer som ikkje er telde, blir ikkje
-- rørte.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

create or replace function public.pipe_inventur(p_linjer jsonb, p_merknad text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_linje jsonb;
  v_type public.pipe_types;
  v_telt numeric;
  v_diff numeric;
  v_telde int := 0;
  v_avvik int := 0;
  v_note text := 'Inventur ' || to_char(now() at time zone 'Europe/Oslo', 'DD.MM.YYYY')
                 || coalesce(' – ' || nullif(btrim(coalesce(p_merknad, '')), ''), '');
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_linjer is null or jsonb_typeof(p_linjer) <> 'array' or jsonb_array_length(p_linjer) = 0 then
    raise exception 'Ingenting er telt';
  end if;
  if jsonb_array_length(p_linjer) > 5000 then
    raise exception 'For mange linjer i én inventur';
  end if;
  if length(coalesce(p_merknad, '')) > 300 then
    raise exception 'Merknaden er for lang (høyst 300 tegn)';
  end if;

  for v_linje in select * from jsonb_array_elements(p_linjer)
  loop
    if coalesce(v_linje ->> 'telt', '') !~ '^-?[0-9]+(\.[0-9]+)?$' then
      raise exception 'Ugyldig antall på en av varene';
    end if;
    v_telt := round((v_linje ->> 'telt')::numeric, 2);
    if v_telt < 0 then
      raise exception 'Et telt antall kan ikke være under null';
    end if;
    if v_telt > 1000000 then
      raise exception 'Antallet er urimelig stort';
    end if;

    -- Låsen: eit uttak midt i inventuren ventar, så differansen blir rekna mot
    -- det som faktisk står i basen når teljinga blir lagra.
    select * into v_type from public.pipe_types where id = (v_linje ->> 'pipe_type_id')::uuid for update;
    if not found then
      raise exception 'En av varene finnes ikke lenger. Last siden på nytt.';
    end if;

    v_telde := v_telde + 1;
    v_diff := v_telt - v_type.stock;
    if v_diff <> 0 then
      v_avvik := v_avvik + 1;
      update public.pipe_types set stock = v_telt where id = v_type.id;
      insert into public.pipe_stock_log (pipe_type_id, pipe_name, change, balance_after, reason, note)
      values (v_type.id, v_type.name, v_diff, v_telt, 'opptelling', v_note);
    end if;
  end loop;

  return jsonb_build_object('telde', v_telde, 'avvik', v_avvik);
end;
$$;

revoke all on function public.pipe_inventur(jsonb, text) from public, anon;
grant execute on function public.pipe_inventur(jsonb, text) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014220000_katalog_telleliste_2025.sql
-- ══════════════════════════════════════════════════════════════════════

-- Varene frå tellelista til Brødrene Dahl (kundenr. 30015006, 20.01.2026) som
-- ikkje fanst i katalogen.
--
-- Tellelista har 272 varelinjer. 45 av dei låg alt her med same varenummer og blir
-- ikkje rørte – namn, pris og hylle kan vere retta for hand. Dei 227 andre kjem inn
-- under:
--
--   Overvannsrør                 9
--   Avløpsrør                    1
--   Drensrør                     1
--   PE trykkrør                  5
--   PVC trykkrør                 7
--   Kabelrør                     9
--   Deler overvann              11
--   Deler avløp                 18
--   PE-deler                    12
--   Innvendig avløp (Wafix)     17
--   Koblinger og kraner         25
--   Messingdeler                54
--   Ventiler og vannverk        26
--   Kummer og lokk              25
--   Diverse                      7
--
-- Eininga er den Dahl tel i. Eit rør som står som STK i lista er éi lengd, og
-- prisen er per lengd, så det kjem inn som «stk» – ikkje omrekna til meter, for
-- lista seier ikkje alltid kor lang lengda er. Kveil, trommel, eske og flaske
-- blir òg «stk», med eininga i namnet.
--
-- Prisen i lista er netto innkjøpspris eks. mva. Han blir cost_price, og
-- salsprisen blir rekna med påslaget som står i innstillingane no.
--
-- Beholdninga blir 0 som resten av katalogen. Teljinga er frå januar og skal
-- ikkje stå som sanning om lageret i dag.
--
-- KØYRER BERRE FØRSTE GONG, same grunn som i katalog_dahl: supabase-setup.sql
-- blir køyrd på nytt for kvar ny migrasjon. Ligg nokon av desse varene der
-- frå før, er dette ei omkøyring, og ingenting skjer – heller ikkje for ei vare
-- kontoret har sletta med vilje.

drop table if exists _telleliste_2025;
create temporary table _telleliste_2025 (
  kategori text, name text, sku text, qr_slug text, cost numeric, sort_order integer
);

insert into _telleliste_2025 (kategori, name, sku, qr_slug, cost, sort_order) values
  ('Overvannsrør', 'Overvannsrør Pragma 110/97-6m sort', '3074509', 'overvannsror-pragma-110-97-6m-sort', 249.6, 101),
  ('Overvannsrør', 'Overvannsrør Pragma 160/139-6m sort', '3074524', 'overvannsror-pragma-160-139-6m-sort', 524.16, 102),
  ('Overvannsrør', 'Overvannsrør Pragma 200/174-6m sort', '3074534', 'overvannsror-pragma-200-174-6m-sort', 823.68, 103),
  ('Overvannsrør', 'Overvannsrør Pragma Infra 300-6m', '3074973', 'overvannsror-pragma-infra-300-6m', 1891.2, 104),
  ('Overvannsrør', 'Overvannsrør Pragma Infra 400-6m', '3074974', 'overvannsror-pragma-infra-400-6m', 3408, 105),
  ('Overvannsrør', 'Rør overvann 110 mm sort PP', '3023751', 'ror-overvann-110-mm-sort-pp', 654.72, 106),
  ('Overvannsrør', 'Rør overvann 160 mm sort PP', '3023753', 'ror-overvann-160-mm-sort-pp', 1497.6, 107),
  ('Overvannsrør', 'Rør overvann 200 mm sort PP', '3023754', 'ror-overvann-200-mm-sort-pp', 1977.6, 108),
  ('Overvannsrør', 'Rør overvann 800 X-Stream 6 m', '3100516', 'ror-overvann-800-x-stream-6-m', 21984, 109),
  ('Avløpsrør', 'Stigerør Pragma spillvann 400-6m RB', '3080809', 'stigeror-pragma-spillvann-400-6m-rb', 6990, 101),
  ('Drensrør', 'Drensrør Pragma toppslisset 110/97 6 m', '3070809', 'drensror-pragma-toppslisset-110-97-6-m', 192, 101),
  ('PE trykkrør', 'Rør 110 mm PE100 SDR17 6 m', '2395159', 'ror-110-mm-pe100-sdr17-6-m', 728.64, 101),
  ('PE trykkrør', 'Rør 160 mm PE100 SDR17 6 m', '2395162', 'ror-160-mm-pe100-sdr17-6-m', 1417.68, 102),
  ('PE trykkrør', 'Rør 200 mm PE100 SDR17 6 m', '2395163', 'ror-200-mm-pe100-sdr17-6-m', 2257.2, 103),
  ('PE trykkrør', 'Rør 32 mm PE100 SDR11 PN10', '2395108', 'ror-32-mm-pe100-sdr11-pn10', 73.71, 104),
  ('PE trykkrør', 'Rør 50 mm PE100 SDR11 PN10', '2395111', 'ror-50-mm-pe100-sdr11-pn10', 181.44, 105),
  ('PVC trykkrør', 'Bend 110 mm 11° PVC m/1 muffe', '2351824', 'bend-110-mm-11gr-pvc-m-1-muffe', 546.5, 101),
  ('PVC trykkrør', 'Bend 110 mm 90° PVC m/1 muffe', '2351849', 'bend-110-mm-90gr-pvc-m-1-muffe', 843.5, 102),
  ('PVC trykkrør', 'Bend 160 mm 22° PVC m/1 muffe', '2351859', 'bend-160-mm-22gr-pvc-m-1-muffe', 1190, 103),
  ('PVC trykkrør', 'Bend 160 mm 30° PVC m/1 muffe', '2351864', 'bend-160-mm-30gr-pvc-m-1-muffe', 1190, 104),
  ('PVC trykkrør', 'Trykkrør 110 mm PVC PN12,5', '2350449', 'trykkror-110-mm-pvc-pn12-5', 732, 105),
  ('PVC trykkrør', 'Trykkrør 160 mm PVC PN12,5', '2350459', 'trykkror-160-mm-pvc-pn12-5', 1489.8, 106),
  ('PVC trykkrør', 'Trykkrør 315 mm PVC PN12,5', '2350494', 'trykkror-315-mm-pvc-pn12-5', 5779.2, 107),
  ('Kabelrør', 'Kabelbend 110 mm 15° R2000 rød', '3025867', 'kabelbend-110-mm-15gr-r2000-rod', 441.6, 101),
  ('Kabelrør', 'Kabelbend 75 mm 30° R600 rød', '3025889', 'kabelbend-75-mm-30gr-r600-rod', 537.6, 102),
  ('Kabelrør', 'Kabelrør 110 mm gul PP', '3025861', 'kabelror-110-mm-gul-pp', 301.2, 103),
  ('Kabelrør', 'Kabelrør 110 mm kveil rød DV', '3026021', 'kabelror-110-mm-kveil-rod-dv', 2370, 104),
  ('Kabelrør', 'Kabelrør 110 mm rød PP', '3025856', 'kabelror-110-mm-rod-pp', 301.2, 105),
  ('Kabelrør', 'Kabelrør 160 mm rød PP', '3025863', 'kabelror-160-mm-rod-pp', 717, 106),
  ('Kabelrør', 'Kabelrør 3*40 mm gul DL (trommel)', '3026035', 'kabelror-3-40-mm-gul-dl-trommel', 29900, 107),
  ('Kabelrør', 'Kabelrør 33/40 mm gul GL à 150 m (kveil)', '3110119', 'kabelror-33-40-mm-gul-gl-a-150-m-kveil', 7740, 108),
  ('Kabelrør', 'Kabelrør 75 mm rød PP', '3025854', 'kabelror-75-mm-rod-pp', 199.2, 109),
  ('Deler overvann', 'Løpemuffe 150 X-Stream', '3100662', 'lopemuffe-150-x-stream', 152.2, 101),
  ('Deler overvann', 'Pakning 100 X-Stream', '3100671', 'pakning-100-x-stream', 22.17, 102),
  ('Deler overvann', 'Pakning 150 X-Stream', '3100672', 'pakning-150-x-stream', 27.5, 103),
  ('Deler overvann', 'Pakning 200 X-Stream', '3100673', 'pakning-200-x-stream', 45.3, 104),
  ('Deler overvann', 'Pakning 250 X-Stream', '3100674', 'pakning-250-x-stream', 66.9, 105),
  ('Deler overvann', 'Pakning 300 X-Stream', '3100675', 'pakning-300-x-stream', 120.4, 106),
  ('Deler overvann', 'Pakning 400 X-Stream', '3100676', 'pakning-400-x-stream', 140.9, 107),
  ('Deler overvann', 'Pakning 500 X-Stream', '3100677', 'pakning-500-x-stream', 272.4, 108),
  ('Deler overvann', 'Pakning 600 X-Stream', '3100678', 'pakning-600-x-stream', 325.4, 109),
  ('Deler overvann', 'Pakning 800 X-Stream', '3100679', 'pakning-800-x-stream', 822, 110),
  ('Deler overvann', 'Reduksjon 200/150 X-Stream', '3100607', 'reduksjon-200-150-x-stream', 609, 111),
  ('Deler avløp', 'Bend 125 mm 15° PP', '2252299', 'bend-125-mm-15gr-pp', 83.4, 101),
  ('Deler avløp', 'Bend 125 mm 45° PP', '2252309', 'bend-125-mm-45gr-pp', 83.4, 102),
  ('Deler avløp', 'Bend 250 mm 15° PP', '2252484', 'bend-250-mm-15gr-pp', 843.7, 103),
  ('Deler avløp', 'Bend 250 mm 30° PP', '2252494', 'bend-250-mm-30gr-pp', 867.3, 104),
  ('Deler avløp', 'Bend 250 mm 30° PP lang', '2251834', 'bend-250-mm-30gr-pp-lang', 2313.4, 105),
  ('Deler avløp', 'Bend 250 mm 45° PP', '2252499', 'bend-250-mm-45gr-pp', 908, 106),
  ('Deler avløp', 'Bend 315 mm 15° PP', '2252559', 'bend-315-mm-15gr-pp', 1308.3, 107),
  ('Deler avløp', 'Bend 315 mm 45° PP', '2252574', 'bend-315-mm-45gr-pp', 1829.7, 108),
  ('Deler avløp', 'Bend 400 mm 30° PP', '2252689', 'bend-400-mm-30gr-pp', 3900, 109),
  ('Deler avløp', 'Dobbelmuffe 250 mm PP grunnavløp', '2255044', 'dobbelmuffe-250-mm-pp-grunnavlop', 433.9, 110),
  ('Deler avløp', 'Dobbelmuffe 315 mm PP grunnavløp', '2255054', 'dobbelmuffe-315-mm-pp-grunnavlop', 889.1, 111),
  ('Deler avløp', 'Dobbelmuffe 400 mm PP grunnavløp', '2255064', 'dobbelmuffe-400-mm-pp-grunnavlop', 2175, 112),
  ('Deler avløp', 'Grenrør 160 x 125 mm PP', '2253049', 'grenror-160-x-125-mm-pp', 145.2, 113),
  ('Deler avløp', 'Grenrør 200 x 200 mm PP', '2253105', 'grenror-200-x-200-mm-pp', 738, 114),
  ('Deler avløp', 'Grenrør 250 x 160 mm PP', '2253159', 'grenror-250-x-160-mm-pp', 1701, 115),
  ('Deler avløp', 'Grenrør 315 x 160 mm PP', '2253239', 'grenror-315-x-160-mm-pp', 2241, 116),
  ('Deler avløp', 'Overgang 160x110 mm PP eksentrisk', '2255429', 'overgang-160x110-mm-pp-eksentrisk', 79, 117),
  ('Deler avløp', 'Overgang 315x250 mm PP eksentrisk', '2255534', 'overgang-315x250-mm-pp-eksentrisk', 1221, 118),
  ('PE-deler', 'Albue elektrosveis 50 mm 90°', '2462087', 'albue-elektrosveis-50-mm-90gr', 157.42, 101),
  ('PE-deler', 'Albue elektrosveis 63 mm 90°', '2462089', 'albue-elektrosveis-63-mm-90gr', 180.2, 102),
  ('PE-deler', 'Albue elektrosveis 90 mm 45°', '2462143', 'albue-elektrosveis-90-mm-45gr', 317.9, 103),
  ('PE-deler', 'Muffe 40 mm strekkfast PN16', '2537739', 'muffe-40-mm-strekkfast-pn16', 116.9, 104),
  ('PE-deler', 'Muffe 50 mm strekkfast PN16', '2537744', 'muffe-50-mm-strekkfast-pn16', 159.6, 105),
  ('PE-deler', 'Muffe elektrosveis 32 mm', '2462007', 'muffe-elektrosveis-32-mm', 50.66, 106),
  ('PE-deler', 'Muffe elektrosveis 50 mm', '2462012', 'muffe-elektrosveis-50-mm', 82.28, 107),
  ('PE-deler', 'Muffe elektrosveis 63 mm', '2462014', 'muffe-elektrosveis-63-mm', 86.36, 108),
  ('PE-deler', 'Støttehylse innvendig 160 SDR11', '2081974', 'stottehylse-innvendig-160-sdr11', 603.75, 109),
  ('PE-deler', 'Støttehylse innvendig 75 SDR11', '2081957', 'stottehylse-innvendig-75-sdr11', 332.5, 110),
  ('PE-deler', 'Støttehylse innvendig 90 SDR11', '2081961', 'stottehylse-innvendig-90-sdr11', 395.5, 111),
  ('PE-deler', 'T-rør 50 mm PN6/10 PRK', '2511244', 't-ror-50-mm-pn6-10-prk', 1001, 112),
  ('Innvendig avløp (Wafix)', 'Bend 110x15° sort Wafix PP', '2215329', 'bend-110x15gr-sort-wafix-pp', 65.45, 101),
  ('Innvendig avløp (Wafix)', 'Bend 110x30° sort Wafix PP', '2215332', 'bend-110x30gr-sort-wafix-pp', 65.45, 102),
  ('Innvendig avløp (Wafix)', 'Bend 110x45° sort Wafix PP', '2215334', 'bend-110x45gr-sort-wafix-pp', 65.45, 103),
  ('Innvendig avløp (Wafix)', 'Bend 110x88,5° sort Wafix PP', '2215338', 'bend-110x88-5gr-sort-wafix-pp', 71.75, 104),
  ('Innvendig avløp (Wafix)', 'Bend 15° 90 mm Wafix PP', '2214011', 'bend-15gr-90-mm-wafix-pp', 56.35, 105),
  ('Innvendig avløp (Wafix)', 'Bend 30° 90 mm Wafix PP', '2214012', 'bend-30gr-90-mm-wafix-pp', 56.35, 106),
  ('Innvendig avløp (Wafix)', 'Bend 75x30° sort Wafix PP', '2215331', 'bend-75x30gr-sort-wafix-pp', 42.9, 107),
  ('Innvendig avløp (Wafix)', 'Bend 75x45° sort Wafix PP', '2215333', 'bend-75x45gr-sort-wafix-pp', 42.9, 108),
  ('Innvendig avløp (Wafix)', 'Bend 75x88,5° sort Wafix PP', '2215337', 'bend-75x88-5gr-sort-wafix-pp', 45.5, 109),
  ('Innvendig avløp (Wafix)', 'Bend 90 mm x 45° PP Wafix sort', '2214837', 'bend-90-mm-x-45gr-pp-wafix-sort', 56, 110),
  ('Innvendig avløp (Wafix)', 'Bend sort 75x15° Wafix PP', '2215328', 'bend-sort-75x15gr-wafix-pp', 42.9, 111),
  ('Innvendig avløp (Wafix)', 'Dobbeltmuffe hvit 32 Wafix PP', '2214502', 'dobbeltmuffe-hvit-32-wafix-pp', 27.09, 112),
  ('Innvendig avløp (Wafix)', 'Dobbeltmuffe sort 75 mm Wafix PP', '2215324', 'dobbeltmuffe-sort-75-mm-wafix-pp', 36.75, 113),
  ('Innvendig avløp (Wafix)', 'Grenrør 75/75x45° sort Wafix PP', '2215343', 'grenror-75-75x45gr-sort-wafix-pp', 63, 114),
  ('Innvendig avløp (Wafix)', 'Løpemuffe 90 mm PP Wafix sort', '2214845', 'lopemuffe-90-mm-pp-wafix-sort', 65.8, 115),
  ('Innvendig avløp (Wafix)', 'Reduksjon 110/75 mm sort Wafix', '2215358', 'reduksjon-110-75-mm-sort-wafix', 46.55, 116),
  ('Innvendig avløp (Wafix)', 'Ters f/muffe 110 mm sort Wafix', '2215365', 'ters-f-muffe-110-mm-sort-wafix', 59.85, 117),
  ('Koblinger og kraner', 'Albue 32 mm 90° messing', '2561934', 'albue-32-mm-90gr-messing', 284, 101),
  ('Koblinger og kraner', 'Albue 40 mm 90° messing', '2561939', 'albue-40-mm-90gr-messing', 600.25, 102),
  ('Koblinger og kraner', 'Bakkekran til PE-rør, 63mm, messing', '3383328', 'bakkekran-til-pe-ror-63mm-messing', 3013.5, 103),
  ('Koblinger og kraner', 'Bakkekran til PE-rør, messing', '3383324', 'bakkekran-til-pe-ror-messing', 1634.5, 104),
  ('Koblinger og kraner', 'Bakkekran til PE-rør, Ø63 mm, messing', '3383419', 'bakkekran-til-pe-ror-o63-mm-messing', 2887.5, 105),
  ('Koblinger og kraner', 'Flexi adapter 20-27 x 25', '2564202', 'flexi-adapter-20-27-x-25', 309.75, 106),
  ('Koblinger og kraner', 'Flexi adapter 27-35 x 25', '2564203', 'flexi-adapter-27-35-x-25', 374.5, 107),
  ('Koblinger og kraner', 'Isiflo sprint tippunion 32 x 3/4"', '2569664', 'isiflo-sprint-tippunion-32-x-3-4', 85.4, 108),
  ('Koblinger og kraner', 'Isiflo sprint tippunion 50x1.1/2"', '2569662', 'isiflo-sprint-tippunion-50x1-1-2', 185.1, 109),
  ('Koblinger og kraner', 'Isiflo sprint union 40 x 40 mm', '2569654', 'isiflo-sprint-union-40-x-40-mm', 243.9, 110),
  ('Koblinger og kraner', 'Isiflo sprint union 40 x1.1/4"', '2569673', 'isiflo-sprint-union-40-x1-1-4', 204.75, 111),
  ('Koblinger og kraner', 'Isiflo sprint union 50 x1.1/2"', '2569674', 'isiflo-sprint-union-50-x1-1-2', 248.5, 112),
  ('Koblinger og kraner', 'Plugg Isiflo 32 nr 145', '2563234', 'plugg-isiflo-32-nr-145', 114.45, 113),
  ('Koblinger og kraner', 'Plugg Isiflo 40 nr 145', '2563239', 'plugg-isiflo-40-nr-145', 161.35, 114),
  ('Koblinger og kraner', 'Reduksjonsinnlegg Isiflo 32 x 25', '2562834', 'reduksjonsinnlegg-isiflo-32-x-25', 190.75, 115),
  ('Koblinger og kraner', 'Reduksjonsinnlegg Isiflo 40 x 32', '2562839', 'reduksjonsinnlegg-isiflo-40-x-32', 239.75, 116),
  ('Koblinger og kraner', 'Reduksjonsinnlegg Isiflo 50 x 40', '2562844', 'reduksjonsinnlegg-isiflo-50-x-40', 308, 117),
  ('Koblinger og kraner', 'Reduksjonsinnlegg Isiflo 63 x 50', '2561178', 'reduksjonsinnlegg-isiflo-63-x-50', 523.25, 118),
  ('Koblinger og kraner', 'T-rør m/3 kpl. Isiflo 32', '2562434', 't-ror-m-3-kpl-isiflo-32', 433.6, 119),
  ('Koblinger og kraner', 'T-rør m/3 kpl. Isiflo 40', '2562439', 't-ror-m-3-kpl-isiflo-40', 708.4, 120),
  ('Koblinger og kraner', 'T-rør m/3 kpl. Isiflo 50', '2562444', 't-ror-m-3-kpl-isiflo-50', 1003.8, 121),
  ('Koblinger og kraner', 'T-rør m/3 kpl. Isiflo 63', '2561173', 't-ror-m-3-kpl-isiflo-63', 1462.2, 122),
  ('Koblinger og kraner', 'Tippunion Isiflo 32 x 3/4"', '2561534', 'tippunion-isiflo-32-x-3-4', 290.5, 123),
  ('Koblinger og kraner', 'Tippunion Isiflo 75 x 2.1/2-2"', '2561459', 'tippunion-isiflo-75-x-2-1-2-2', 1907.5, 124),
  ('Koblinger og kraner', 'Tippunion iJoint 75-2 1/2"PN16', '2538527', 'tippunion-ijoint-75-2-1-2-pn16', 269.5, 125),
  ('Messingdeler', 'Albue messing 1 1/2" R', '5020108', 'albue-messing-1-1-2-r', 279.72, 101),
  ('Messingdeler', 'Albue messing 1 1/4" R', '5020107', 'albue-messing-1-1-4-r', 139.1, 102),
  ('Messingdeler', 'Albue messing 1" R', '5020106', 'albue-messing-1-r', 76.73, 103),
  ('Messingdeler', 'Albue messing 3/4" R', '5020105', 'albue-messing-3-4-r', 56.32, 104),
  ('Messingdeler', 'Ansatsnippel messing 1 1/2" R', '5020378', 'ansatsnippel-messing-1-1-2-r', 78.25, 105),
  ('Messingdeler', 'Ansatsnippel messing 1 1/4" R', '5020377', 'ansatsnippel-messing-1-1-4-r', 57.08, 106),
  ('Messingdeler', 'Ansatsnippel messing 1" R', '5020376', 'ansatsnippel-messing-1-r', 39.69, 107),
  ('Messingdeler', 'Ansatsnippel messing 2" R', '5020379', 'ansatsnippel-messing-2-r', 125.87, 108),
  ('Messingdeler', 'Ansatsnippel messing 3/4" R', '5020375', 'ansatsnippel-messing-3-4-r', 24.04, 109),
  ('Messingdeler', 'Kappe messing 1 1/2" R', '5020158', 'kappe-messing-1-1-2-r', 131.17, 110),
  ('Messingdeler', 'Kappe messing 1 1/4" R', '5020157', 'kappe-messing-1-1-4-r', 99.79, 111),
  ('Messingdeler', 'Kappe messing 1" R', '5020156', 'kappe-messing-1-r', 53.68, 112),
  ('Messingdeler', 'Kappe messing 2" R', '5020259', 'kappe-messing-2-r', 194.67, 113),
  ('Messingdeler', 'Kappe messing 3/4" R', '5020255', 'kappe-messing-3-4-r', 37.69, 114),
  ('Messingdeler', 'Muffe messing 1 1/2" R', '5020298', 'muffe-messing-1-1-2-r', 131.17, 115),
  ('Messingdeler', 'Muffe messing 1 1/4" R', '5020297', 'muffe-messing-1-1-4-r', 106.22, 116),
  ('Messingdeler', 'Muffe messing 1" R', '5020296', 'muffe-messing-1-r', 57.83, 117),
  ('Messingdeler', 'Muffe messing 2" R', '5020299', 'muffe-messing-2-r', 245.7, 118),
  ('Messingdeler', 'Muffe messing 3/4" R', '5020295', 'muffe-messing-3-4-r', 35.23, 119),
  ('Messingdeler', 'Nippelmuffe messing 1 1/2" R', '5020338', 'nippelmuffe-messing-1-1-2-r', 117.94, 120),
  ('Messingdeler', 'Nippelmuffe messing 1 1/4" R', '5020337', 'nippelmuffe-messing-1-1-4-r', 87.32, 121),
  ('Messingdeler', 'Nippelmuffe messing 1"x1 1/4"', '5020363', 'nippelmuffe-messing-1-x1-1-4', 105.46, 122),
  ('Messingdeler', 'Nippelmuffe messing 3/4" R', '5020335', 'nippelmuffe-messing-3-4-r', 37.69, 123),
  ('Messingdeler', 'Overgang ansatsnippel 1 1/2"x 1"', '5020404', 'overgang-ansatsnippel-1-1-2-x-1', 97.9, 124),
  ('Messingdeler', 'Overgang ansatsnippel 1 1/2"x 3/4"', '5020403', 'overgang-ansatsnippel-1-1-2-x-3-4', 110, 125),
  ('Messingdeler', 'Overgang ansatsnippel 1 1/2"x1 1/4"', '5020405', 'overgang-ansatsnippel-1-1-2-x1-1-4', 89.59, 126),
  ('Messingdeler', 'Overgang ansatsnippel 1 1/4"x 3/4"', '5020401', 'overgang-ansatsnippel-1-1-4-x-3-4', 75.98, 127),
  ('Messingdeler', 'Overgang ansatsnippel 1"x 1/2"', '5020398', 'overgang-ansatsnippel-1-x-1-2', 48.01, 128),
  ('Messingdeler', 'Overgang ansatsnippel 1"x 3/4"', '5020399', 'overgang-ansatsnippel-1-x-3-4', 48.01, 129),
  ('Messingdeler', 'Overgang ansatsnippel 2"x 1"', '5020406', 'overgang-ansatsnippel-2-x-1', 175.39, 130),
  ('Messingdeler', 'Overgang ansatsnippel 2"x1 1/2"', '5020408', 'overgang-ansatsnippel-2-x1-1-2', 150.44, 131),
  ('Messingdeler', 'Overgang ansatsnippel 2"x1 1/4"', '5020407', 'overgang-ansatsnippel-2-x1-1-4', 153.85, 132),
  ('Messingdeler', 'Overgang ansatsnippel 3/4"x 1/2"', '5020397', 'overgang-ansatsnippel-3-4-x-1-2', 34.13, 133),
  ('Messingdeler', 'Overgangsmuffe 1 1/2" R x 1 1/4" R', '5020325', 'overgangsmuffe-1-1-2-r-x-1-1-4-r', 146.66, 134),
  ('Messingdeler', 'Overgangsmuffe 1 1/2" R x 1" R', '5020324', 'overgangsmuffe-1-1-2-r-x-1-r', 124.74, 135),
  ('Messingdeler', 'Overgangsmuffe 1 1/4" R x 1" R', '5020323', 'overgangsmuffe-1-1-4-r-x-1-r', 107.73, 136),
  ('Messingdeler', 'Overgangsmuffe 1 1/4" R x 3/4" R', '5020322', 'overgangsmuffe-1-1-4-r-x-3-4-r', 103.19, 137),
  ('Messingdeler', 'Overgangsmuffe 1" R x 3/4" R', '5020321', 'overgangsmuffe-1-r-x-3-4-r', 72.58, 138),
  ('Messingdeler', 'Overgangsmuffe 2" R x 1 1/2" R', '5020327', 'overgangsmuffe-2-r-x-1-1-2-r', 292.95, 139),
  ('Messingdeler', 'Overgangsmuffe 2" R x 1 1/4" R', '5020326', 'overgangsmuffe-2-r-x-1-1-4-r', 292.95, 140),
  ('Messingdeler', 'Overgangsnippel 1 1/2"x 1"', '5020439', 'overgangsnippel-1-1-2-x-1', 80.51, 141),
  ('Messingdeler', 'Overgangsnippel 1 1/2"x 3/4"', '5020438', 'overgangsnippel-1-1-2-x-3-4', 80.51, 142),
  ('Messingdeler', 'Overgangsnippel 1 1/4"x 3/4"', '5020435', 'overgangsnippel-1-1-4-x-3-4', 66.15, 143),
  ('Messingdeler', 'Overgangsnippel 2 1/2"x 2"', '5020446', 'overgangsnippel-2-1-2-x-2', 194.67, 144),
  ('Messingdeler', 'Overgangsnippel 2"x 1"', '5020442', 'overgangsnippel-2-x-1', 125.87, 145),
  ('Messingdeler', 'Overgangsnippel 2"x1 1/2"', '5020444', 'overgangsnippel-2-x1-1-2', 125.87, 146),
  ('Messingdeler', 'Overgangsnippel 2"x1 1/4"', '5020443', 'overgangsnippel-2-x1-1-4', 125.87, 147),
  ('Messingdeler', 'Overgangsnippel 3/4"x 1/2"', '5020429', 'overgangsnippel-3-4-x-1-2', 19.77, 148),
  ('Messingdeler', 'Plugg messing 1 1/2" R', '5020488', 'plugg-messing-1-1-2-r', 91.85, 149),
  ('Messingdeler', 'Plugg messing 1 1/4" R', '5020487', 'plugg-messing-1-1-4-r', 60.1, 150),
  ('Messingdeler', 'Plugg messing 1" R', '5020486', 'plugg-messing-1-r', 42.34, 151),
  ('Messingdeler', 'Plugg messing 3/4" R', '5020485', 'plugg-messing-3-4-r', 34.13, 152),
  ('Messingdeler', 'T-rør messing 1 1/4" R', '5020507', 't-ror-messing-1-1-4-r', 182.2, 153),
  ('Messingdeler', 'T-rør messing 2" R', '5020509', 't-ror-messing-2-r', 485.73, 154),
  ('Ventiler og vannverk', 'Anboringsklammer 110 x 1" AVK', '3326979', 'anboringsklammer-110-x-1-avk', 798, 101),
  ('Ventiler og vannverk', 'Anboringsklammer 160 x 1" AVK', '3326993', 'anboringsklammer-160-x-1-avk', 1452.5, 102),
  ('Ventiler og vannverk', 'Anboringsklammer 160 x 2" AVK', '3327003', 'anboringsklammer-160-x-2-avk', 1452.5, 103),
  ('Ventiler og vannverk', 'Anboringsklammer 63 x 1.1/2" AVK', '3326956', 'anboringsklammer-63-x-1-1-2-avk', 607.25, 104),
  ('Ventiler og vannverk', 'Anboringsklammer 75 x 1" AVK', '3326959', 'anboringsklammer-75-x-1-avk', 677.25, 105),
  ('Ventiler og vannverk', 'Anboringsklammer 90 x 1" AVK', '3326969', 'anboringsklammer-90-x-1-avk', 677.25, 106),
  ('Ventiler og vannverk', 'Anboringssperre ZAK46 spiss/muffe', '2070192', 'anboringssperre-zak46-spiss-muffe', 2557.4, 107),
  ('Ventiler og vannverk', 'Blindflens (X), DN100 PN10/16', '2041008', 'blindflens-x-dn100-pn10-16', 408.5, 108),
  ('Ventiler og vannverk', 'Blindplugg ZAK46', '2070122', 'blindplugg-zak46', 393.3, 109),
  ('Ventiler og vannverk', 'Brannventil DN100 mm', '5577709', 'brannventil-dn100-mm', 2593.5, 110),
  ('Ventiler og vannverk', 'Flense t-rør 100 duktilt', '2041919', 'flense-t-ror-100-duktilt', 1854.4, 111),
  ('Ventiler og vannverk', 'Flense t-rør 150 duktilt', '2041929', 'flense-t-ror-150-duktilt', 2477.6, 112),
  ('Ventiler og vannverk', 'Kuleventil 1 1/2" avstengingsfri, m/hendel', '5600916', 'kuleventil-1-1-2-avstengingsfri-m-hendel', 560.8, 113),
  ('Ventiler og vannverk', 'Kuleventil 1" avstengingsfri, m/hendel', '5600912', 'kuleventil-1-avstengingsfri-m-hendel', 232.5, 114),
  ('Ventiler og vannverk', 'Mellomring 150 - 1.1/2" S-1450', '5635613', 'mellomring-150-1-1-2-s-1450', 1493.4, 115),
  ('Ventiler og vannverk', 'Mellomring, DN200', '5636684', 'mellomring-dn200', 3321.2, 116),
  ('Ventiler og vannverk', 'Muffesikring, DN100/Ø110', '2071606', 'muffesikring-dn100-o110', 1227.4, 117),
  ('Ventiler og vannverk', 'Nøkkeltopp høyre 100/150 AVK', '5510839', 'nokkeltopp-hoyre-100-150-avk', 203, 118),
  ('Ventiler og vannverk', 'Ratt 100-150 for sluseventil', '5502009', 'ratt-100-150-for-sluseventil', 666.75, 119),
  ('Ventiler og vannverk', 'Sluseventil DN50 epoxy PN16', '5513622', 'sluseventil-dn50-epoxy-pn16', 2275.4, 120),
  ('Ventiler og vannverk', 'Sluseventil, DN100, HL, PN16', '5510039', 'sluseventil-dn100-hl-pn16', 4165, 121),
  ('Ventiler og vannverk', 'Spindelforlenger, teleskop', '3354623', 'spindelforlenger-teleskop-3354623', 1386, 122),
  ('Ventiler og vannverk', 'Spindelforlenger, teleskop', '3354723', 'spindelforlenger-teleskop-3354723', 1701, 123),
  ('Ventiler og vannverk', 'Sveiseflens plan DN150/168,3', '1901375', 'sveiseflens-plan-dn150-168-3', 1128.5, 124),
  ('Ventiler og vannverk', 'Tippunion ZAK 46x32 mm', '2070136', 'tippunion-zak-46x32-mm', 289.5, 125),
  ('Ventiler og vannverk', 'Ventil-X, DN100, HL, PN16', '5508676', 'ventil-x-dn100-hl-pn16', 32882.5, 126),
  ('Kummer og lokk', 'Kjegle 1600x1000 mm Premod', '2189315', 'kjegle-1600x1000-mm-premod', 6579.4, 101),
  ('Kummer og lokk', 'Kjegle IG-T 1200x650x600 mm', '2181317', 'kjegle-ig-t-1200x650x600-mm', 7202.5, 102),
  ('Kummer og lokk', 'Kumgjennomføring 150 mm F-930', '2108392', 'kumgjennomforing-150-mm-f-930', 437.5, 103),
  ('Kummer og lokk', 'Kumgjennomføring 911 OD105-175', '2108506', 'kumgjennomforing-911-od105-175', 794.5, 104),
  ('Kummer og lokk', 'Kumgjennomføring F910 110', '2108406', 'kumgjennomforing-f910-110', 156.8, 105),
  ('Kummer og lokk', 'Kumgjennomføring F910 160', '2108413', 'kumgjennomforing-f910-160', 185.5, 106),
  ('Kummer og lokk', 'Kumgjennomføring F910 200', '2108416', 'kumgjennomforing-f910-200', 199.5, 107),
  ('Kummer og lokk', 'Kumgjennomføring F910 250', '2108423', 'kumgjennomforing-f910-250', 264.25, 108),
  ('Kummer og lokk', 'Kumgjennomføring F910 400', '2108428', 'kumgjennomforing-f910-400', 467.25, 109),
  ('Kummer og lokk', 'Kumgjennomføring F911 200-280', '2108509', 'kumgjennomforing-f911-200-280', 1179.5, 110),
  ('Kummer og lokk', 'Kumlokk og ramme Ø315 D400', '3237163', 'kumlokk-og-ramme-o315-d400', 1320, 111),
  ('Kummer og lokk', 'Kumlokk og ramme Ø650 flytende D400', '3237651', 'kumlokk-og-ramme-o650-flytende-d400', 2508, 112),
  ('Kummer og lokk', 'Kumring IG-T 1200x300 mm', '2181292', 'kumring-ig-t-1200x300-mm', 5654.8, 113),
  ('Kummer og lokk', 'Kumring IG-T 1600x300 mm', '2181298', 'kumring-ig-t-1600x300-mm', 8844, 114),
  ('Kummer og lokk', 'Kumring IG-T 1600x500 mm', '2181299', 'kumring-ig-t-1600x500-mm', 8844, 115),
  ('Kummer og lokk', 'Kumring IG-T 2000x500 mm', '2181303', 'kumring-ig-t-2000x500-mm', 12495.5, 116),
  ('Kummer og lokk', 'Kuppelrist 650/640 lav', '3300513', 'kuppelrist-650-640-lav', 1688.5, 117),
  ('Kummer og lokk', 'Rennestens ramme/rist, for Ø400', '3300732', 'rennestens-ramme-rist-for-o400', 2376, 118),
  ('Kummer og lokk', 'Ristlokk URL 650 (NSRL)', '3302402', 'ristlokk-url-650-nsrl', 3030.5, 119),
  ('Kummer og lokk', 'Spyle-/inspeksjonskum 110x315 rettløp', '3222705', 'spyle-inspeksjonskum-110x315-rettlop', 1806, 120),
  ('Kummer og lokk', 'Spyle-/inspeksjonskum 160x315 høy/ven', '3222723', 'spyle-inspeksjonskum-160x315-hoy-ven', 3174, 121),
  ('Kummer og lokk', 'Spylekum dobbel gren PE 315', '3222269', 'spylekum-dobbel-gren-pe-315', 16650, 122),
  ('Kummer og lokk', 'Støttering, Ø650 mm', '9821417', 'stottering-o650-mm', 271.7, 123),
  ('Kummer og lokk', 'Teleskoprør 315x375 mm', '3356834', 'teleskopror-315x375-mm', 630, 124),
  ('Kummer og lokk', 'Teleskoptopp 160 mm rundt lokk', '3220697', 'teleskoptopp-160-mm-rundt-lokk', 1872.1, 125),
  ('Diverse', 'Boltesett M16x130 VZ kval. 8.8 (eske)', '3521713', 'boltesett-m16x130-vz-kval-8-8-eske', 198.93, 101),
  ('Diverse', 'Boltesett M20x75 VZ kval. 8.8 (eske)', '3521005', 'boltesett-m20x75-vz-kval-8-8-eske', 230.85, 102),
  ('Diverse', 'Gjengestag M12 x 1000 mm VZ 8.8', '3476769', 'gjengestag-m12-x-1000-mm-vz-8-8', 54.26, 103),
  ('Diverse', 'Kobbertråd KGF (7*2,24) trommel 500 m', '3025979', 'kobbertrad-kgf-7-2-24-trommel-500-m', 31400, 104),
  ('Diverse', 'Rørskjøt fiberrør DBS 14 mm', '3113766', 'rorskjot-fiberror-dbs-14-mm', 80.96, 105),
  ('Diverse', 'Sekskantskrue syrefast M16 x 60 A4', '3521354', 'sekskantskrue-syrefast-m16-x-60-a4', 25.25, 106),
  ('Diverse', 'Superglideks m/silikon 400g (flaske)', '9507871', 'superglideks-m-silikon-400g-flaske', 158.46, 107);

insert into public.pipe_categories (name, color, sort_order)
select v.name, v.color, v.sort_order
from (values
  ('PVC trykkrør', '#7a4f9f', 9),
  ('Kabelrør', '#c0392b', 10),
  ('Innvendig avløp (Wafix)', '#3a3a3a', 11),
  ('Messingdeler', '#b8860b', 12),
  ('Ventiler og vannverk', '#1f6f6f', 13),
  ('Kummer og lokk', '#6b5b4b', 14),
  ('Diverse', '#808080', 15)
) as v(name, color, sort_order)
where not exists (select 1 from public.pipe_types p join _telleliste_2025 t on t.sku = p.sku)
on conflict (name) do nothing;

insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
select
  (select id from public.pipe_categories c where c.name = t.kategori),
  t.name, null, t.sku, t.qr_slug, 'stk', t.cost,
  round(t.cost * (1 + coalesce((select markup_percent from public.pipe_settings where id = 1), 25) / 100), 2),
  0, 0, t.sort_order
from _telleliste_2025 t
where not exists (select 1 from public.pipe_types p join _telleliste_2025 t2 on t2.sku = p.sku)
on conflict do nothing;

drop table _telleliste_2025;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014230000_messing_fra_hylla.sql
-- ══════════════════════════════════════════════════════════════════════

-- Sju messingdeler som står på hylla, men mangla i tellelista frå januar og
-- difor ikkje kom med i 20261014220000_katalog_telleliste_2025. Namn og
-- varenummer er lesne av Dahl-etikettane på kassane, 14.10.2026.
--
-- Etikettane har ingen pris, så både innkjøps- og salsprisen står tomme. Kunden
-- ser «–» i staden for ein pris; kontoret legg prisen inn for hand eller med
-- neste prisimport frå Dahl, som treffer på varenummeret.
--
-- KØYRER BERRE FØRSTE GONG, same grunn som i katalog_dahl: ligg nokon av desse
-- varene der frå før, er dette ei omkøyring, og ingenting skjer.

drop table if exists _messing_fra_hylla;
create temporary table _messing_fra_hylla (name text, sku text, qr_slug text, sort_order integer);

insert into _messing_fra_hylla (name, sku, qr_slug, sort_order) values
  ('Albue messing 2" R', '5020109', 'albue-messing-2-r', 201),
  ('Nippelmuffe messing 1" R', '5020336', 'nippelmuffe-messing-1-r', 202),
  ('Nippelmuffe messing 1"x 3/4"', '5020362', 'nippelmuffe-messing-1-x-3-4', 203),
  ('Overgangsnippel 1"x 3/4"', '5020433', 'overgangsnippel-1-x-3-4', 204),
  ('Overgangsnippel 1 1/4"x 1"', '5020436', 'overgangsnippel-1-1-4-x-1', 205),
  ('Overgangsnippel 1 1/2"x1 1/4"', '5020441', 'overgangsnippel-1-1-2-x1-1-4', 206),
  ('Plugg messing 2" R', '5020489', 'plugg-messing-2-r', 207);

insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
select
  (select id from public.pipe_categories where name = 'Messingdeler'),
  t.name, null, t.sku, t.qr_slug, 'stk', null, null, 0, 0, t.sort_order
from _messing_fra_hylla t
where not exists (select 1 from public.pipe_types p join _messing_fra_hylla t2 on t2.sku = p.sku)
on conflict do nothing;

drop table _messing_fra_hylla;

-- ══════════════════════════════════════════════════════════════════════
-- 20261014240000_overgang_200x160.sql
-- ══════════════════════════════════════════════════════════════════════

-- Overgang for grunnavløp 200x160 i plast, Dahl 2255459. Står på hylla, men
-- mangla i tellelista frå januar. Namn og varenummer er lesne av hylleetiketten,
-- 14.10.2026. Etiketten har ingen pris, så prisane står tomme til neste
-- prisimport eller til kontoret legg dei inn – kunden ser «–».
--
-- Ligg varenummeret der frå før, skjer ingenting ved omkøyring, så namn, pris
-- og beholdning kontoret har lagt inn står. Blir varen sletta, kjem han att neste
-- gong setup-fila blir køyrd – slå han heller av («inaktiv») om han skal bort.

insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
select
  (select id from public.pipe_categories where name = 'Deler avløp'),
  'Overgang grunnavløp 200x160 plast', null, '2255459', 'overgang-grunnavlop-200x160-plast', 'stk', null, null, 0, 0, 201
where not exists (select 1 from public.pipe_types where sku = '2255459')
on conflict do nothing;

-- ══════════════════════════════════════════════════════════════════════
-- 20261015090000_lopemuffe_wafix_110.sql
-- ══════════════════════════════════════════════════════════════════════

-- Løpemuffe PP Wafix sort 110, Dahl 2215327. Står på hylla, men mangla i
-- tellelista frå januar. Namn og varenummer er lesne av hylleetiketten,
-- 15.10.2026. Ingen pris på etiketten, så prisane står tomme til neste
-- prisimport eller til kontoret legg dei inn – kunden ser «–».
--
-- Ligg varenummeret der frå før, skjer ingenting ved omkøyring. Blir varen
-- sletta, kjem han att neste gong setup-fila blir køyrd – slå han heller av.

insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
select
  (select id from public.pipe_categories where name = 'Innvendig avløp (Wafix)'),
  'Løpemuffe 110 mm PP Wafix sort', null, '2215327', 'lopemuffe-110-mm-pp-wafix-sort', 'stk', null, null, 0, 0, 116
where not exists (select 1 from public.pipe_types where sku = '2215327')
on conflict do nothing;

-- ══════════════════════════════════════════════════════════════════════
-- 20261015100000_prisliste_dato.sql
-- ══════════════════════════════════════════════════════════════════════

-- Kva prisliste prisen kjem frå.
--
-- Prislistene frå Dahl blir importerte når dei kjem, og ei liste har sjeldan
-- med alt som ligg i katalogen. Det som ikkje var med, beheld den gamle prisen
-- utan at nokon ser det. Importen viste lista over slike varer før ein trykte,
-- men ho forsvann så snart importen var gjort.
--
-- prisliste_dato er tidspunktet for siste import varen var med i. Alle varene
-- i same import får nøyaktig same verdi (now() er tida transaksjonen starta),
-- så «ikkje med i siste prisliste» er rett og slett «prisliste_dato er ikkje
-- den største». Ei pris som blir retta for hand, rører ikkje feltet: ho kjem
-- ikkje frå ei prisliste.
--
-- Revisjonssporet loggar berre felta det er bede om, så feltet gir ingen
-- støy der.

alter table public.pipe_types add column if not exists prisliste_dato timestamptz;

comment on column public.pipe_types.prisliste_dato is
  'Tidspunktet for siste prisimport varen var med i. null = aldri med i ei prisliste.';

-- Funksjonskroppen er som i 20260831000000_prisimport_bak_tilgangsvakt.sql,
-- med to tillegg. Same signatur, så tilgangane er som før.
--
--  1. prisliste_dato = now() på kvar vare som var med.
--  2. Ei linje kan ha «bekreft»: true. Då var varen med i lista til same
--     innkjøpspris som før, og berre datoen blir sett. Appen sende før berre
--     dei endra linjene; utan dette ville ei vare med uendra pris sett ut som
--     ho mangla i lista. Prisane hennar skal heller ikkje reknast om: ein
--     salspris kontoret har retta for hand, skal stå.
create or replace function public.pipe_import_costs(
  p_rows jsonb,
  p_percent numeric,
  p_round_to numeric default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_round numeric;
  v_updated integer;
  v_unmatched text[];
begin
  -- Same vakt som dei andre skrivefunksjonane. auth.uid() aleine er ikkje nok:
  -- innlogga og autorisert er to ulike ting når kven som helst kan registrere seg.
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang';
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Ingen varelinjer å importere';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'For mange varelinjer i én import';
  end if;
  if p_percent is null or p_percent < 0 or p_percent > 1000 then
    raise exception 'Ugyldig påslag';
  end if;

  v_round := coalesce(nullif(p_round_to, 0), 1);

  -- Tabellen kan liggje att frå ein eldre versjon utan bekreft-kolonnen
  drop table if exists _pipe_import;
  create temporary table _pipe_import (sku text primary key, cost numeric, bekreft boolean not null default false) on commit drop;

  insert into _pipe_import (sku, cost, bekreft)
  select btrim(r ->> 'sku'), (r ->> 'cost')::numeric, coalesce((r ->> 'bekreft')::boolean, false)
  from jsonb_array_elements(p_rows) r
  where btrim(coalesce(r ->> 'sku', '')) <> ''
    and ((r ->> 'cost')::numeric > 0 or coalesce((r ->> 'bekreft')::boolean, false))
  on conflict (sku) do nothing;

  update public.pipe_types t
  set cost_price = case when i.bekreft then t.cost_price else i.cost end,
      price = case when i.bekreft then t.price else round((i.cost * (1 + p_percent / 100)) / v_round) * v_round end,
      prisliste_dato = now()
  from _pipe_import i
  where btrim(t.sku) = i.sku;

  get diagnostics v_updated = row_count;

  -- Varenummer i fila som ikkje finst i katalogen. Grensesnittet tilbyr å
  -- opprette dei, men det skal vere eit eige, medvite val.
  select coalesce(array_agg(i.sku), '{}')
  into v_unmatched
  from _pipe_import i
  where not exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku);

  return jsonb_build_object(
    -- «updated» er varene som fekk ny pris, som før; dei stadfesta kjem i tillegg
    'updated', v_updated - (select count(*) from _pipe_import i where i.bekreft
                              and exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku)),
    'confirmed', (select count(*) from _pipe_import i where i.bekreft
                    and exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku)),
    'received', (select count(*) from _pipe_import),
    'unmatched', to_jsonb(v_unmatched)
  );
end;
$$;

revoke all on function public.pipe_import_costs(jsonb, numeric, numeric) from public, anon;
grant execute on function public.pipe_import_costs(jsonb, numeric, numeric) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261015110000_pakning_gli_1600.sql
-- ══════════════════════════════════════════════════════════════════════

-- Pakning GLI 1600 for betongkumring, Dahl 2182009. Står på hylla, men mangla
-- i tellelista frå januar. Namn og varenummer er lesne av hylleetiketten,
-- 15.10.2026. Ingen pris på etiketten, så prisane står tomme til neste
-- prisimport eller til kontoret legg dei inn – kunden ser «–».
--
-- Ligg varenummeret der frå før, skjer ingenting ved omkøyring. Blir varen
-- sletta, kjem han att neste gong setup-fila blir køyrd – slå han heller av.

insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
select
  (select id from public.pipe_categories where name = 'Kummer og lokk'),
  'Pakning GLI 1600 for betongkumring', null, '2182009', 'pakning-gli-1600-for-betongkumring', 'stk', null, null, 0, 0, 126
where not exists (select 1 from public.pipe_types where sku = '2182009')
on conflict do nothing;

-- ══════════════════════════════════════════════════════════════════════
-- 20261015120000_dimensjon_fra_namnet.sql
-- ══════════════════════════════════════════════════════════════════════

-- Dimensjonen inn i eige felt på varene som berre hadde ho i namnet.
--
-- Varene frå tellelista og hylleetikettane (20261014220000 og seinare) fekk
-- namn som «Bend 250 mm 45° PP» utan dimensjon. Dahl-katalogen har ho i eige
-- felt, og etikettane i QR Admin viser difor «DIMENSJON 150 mm» på dei gamle
-- og ingenting på dei nye. No står ho begge stader, som på dei andre:
-- namna er urørte, og appen hengjer ikkje dimensjonen bak eit namn som alt
-- har henne (pipeLabel i src/lib/format.ts).
--
-- Det første talet i namnet er som regel dimensjonen. Lista er gått gjennom
-- for hand: Isiflo-koplingar har rørdimensjonen, ventilar og flensar DN,
-- kumgjennomføringar måleområdet. Bolter, glidemiddel, kobbertråd og liknande
-- (Diverse) og varer utan mål står utan.
--
-- Berre der feltet er tomt: ein dimensjon kontoret har sett, blir ikkje
-- skriven over, og ei omkøyring gjer ingenting.

update public.pipe_types t
set dimension = d.dimensjon
from (values
  ('3074509', '110/97 mm'), -- Overvannsrør Pragma 110/97-6m sort
  ('3074524', '160/139 mm'), -- Overvannsrør Pragma 160/139-6m sort
  ('3074534', '200/174 mm'), -- Overvannsrør Pragma 200/174-6m sort
  ('3074973', '300 mm'), -- Overvannsrør Pragma Infra 300-6m
  ('3074974', '400 mm'), -- Overvannsrør Pragma Infra 400-6m
  ('3023751', '110 mm'), -- Rør overvann 110 mm sort PP
  ('3023753', '160 mm'), -- Rør overvann 160 mm sort PP
  ('3023754', '200 mm'), -- Rør overvann 200 mm sort PP
  ('3100516', '800 mm'), -- Rør overvann 800 X-Stream 6 m
  ('3080809', '400 mm'), -- Stigerør Pragma spillvann 400-6m RB
  ('3070809', '110/97 mm'), -- Drensrør Pragma toppslisset 110/97 6 m
  ('2395159', '110 mm'), -- Rør 110 mm PE100 SDR17 6 m
  ('2395162', '160 mm'), -- Rør 160 mm PE100 SDR17 6 m
  ('2395163', '200 mm'), -- Rør 200 mm PE100 SDR17 6 m
  ('2395108', '32 mm'), -- Rør 32 mm PE100 SDR11 PN10
  ('2395111', '50 mm'), -- Rør 50 mm PE100 SDR11 PN10
  ('3100662', '150 mm'), -- Løpemuffe 150 X-Stream
  ('3100671', '100 mm'), -- Pakning 100 X-Stream
  ('3100672', '150 mm'), -- Pakning 150 X-Stream
  ('3100673', '200 mm'), -- Pakning 200 X-Stream
  ('3100674', '250 mm'), -- Pakning 250 X-Stream
  ('3100675', '300 mm'), -- Pakning 300 X-Stream
  ('3100676', '400 mm'), -- Pakning 400 X-Stream
  ('3100677', '500 mm'), -- Pakning 500 X-Stream
  ('3100678', '600 mm'), -- Pakning 600 X-Stream
  ('3100679', '800 mm'), -- Pakning 800 X-Stream
  ('3100607', '200/150 mm'), -- Reduksjon 200/150 X-Stream
  ('2252299', '125 mm'), -- Bend 125 mm 15° PP
  ('2252309', '125 mm'), -- Bend 125 mm 45° PP
  ('2252484', '250 mm'), -- Bend 250 mm 15° PP
  ('2252494', '250 mm'), -- Bend 250 mm 30° PP
  ('2251834', '250 mm'), -- Bend 250 mm 30° PP lang
  ('2252499', '250 mm'), -- Bend 250 mm 45° PP
  ('2252559', '315 mm'), -- Bend 315 mm 15° PP
  ('2252574', '315 mm'), -- Bend 315 mm 45° PP
  ('2252689', '400 mm'), -- Bend 400 mm 30° PP
  ('2255044', '250 mm'), -- Dobbelmuffe 250 mm PP grunnavløp
  ('2255054', '315 mm'), -- Dobbelmuffe 315 mm PP grunnavløp
  ('2255064', '400 mm'), -- Dobbelmuffe 400 mm PP grunnavløp
  ('2253049', '160x125 mm'), -- Grenrør 160 x 125 mm PP
  ('2253105', '200x200 mm'), -- Grenrør 200 x 200 mm PP
  ('2253159', '250x160 mm'), -- Grenrør 250 x 160 mm PP
  ('2253239', '315x160 mm'), -- Grenrør 315 x 160 mm PP
  ('2255429', '160x110 mm'), -- Overgang 160x110 mm PP eksentrisk
  ('2255534', '315x250 mm'), -- Overgang 315x250 mm PP eksentrisk
  ('2255459', '200x160 mm'), -- Overgang grunnavløp 200x160 plast
  ('2462087', '50 mm'), -- Albue elektrosveis 50 mm 90°
  ('2462089', '63 mm'), -- Albue elektrosveis 63 mm 90°
  ('2462143', '90 mm'), -- Albue elektrosveis 90 mm 45°
  ('2537739', '40 mm'), -- Muffe 40 mm strekkfast PN16
  ('2537744', '50 mm'), -- Muffe 50 mm strekkfast PN16
  ('2462007', '32 mm'), -- Muffe elektrosveis 32 mm
  ('2462012', '50 mm'), -- Muffe elektrosveis 50 mm
  ('2462014', '63 mm'), -- Muffe elektrosveis 63 mm
  ('2081974', '160 mm'), -- Støttehylse innvendig 160 SDR11
  ('2081957', '75 mm'), -- Støttehylse innvendig 75 SDR11
  ('2081961', '90 mm'), -- Støttehylse innvendig 90 SDR11
  ('2511244', '50 mm'), -- T-rør 50 mm PN6/10 PRK
  ('2561934', '32 mm'), -- Albue 32 mm 90° messing
  ('2561939', '40 mm'), -- Albue 40 mm 90° messing
  ('3383328', '63 mm'), -- Bakkekran til PE-rør, 63mm, messing
  ('3383419', '63 mm'), -- Bakkekran til PE-rør, Ø63 mm, messing
  ('2564202', '20-27 mm'), -- Flexi adapter 20-27 x 25
  ('2564203', '27-35 mm'), -- Flexi adapter 27-35 x 25
  ('2569664', '32 mm'), -- Isiflo sprint tippunion 32 x 3/4"
  ('2569662', '50 mm'), -- Isiflo sprint tippunion 50x1.1/2"
  ('2569654', '40 mm'), -- Isiflo sprint union 40 x 40 mm
  ('2569673', '40 mm'), -- Isiflo sprint union 40 x1.1/4"
  ('2569674', '50 mm'), -- Isiflo sprint union 50 x1.1/2"
  ('2563234', '32 mm'), -- Plugg Isiflo 32 nr 145
  ('2563239', '40 mm'), -- Plugg Isiflo 40 nr 145
  ('2562834', '32x25 mm'), -- Reduksjonsinnlegg Isiflo 32 x 25
  ('2562839', '40x32 mm'), -- Reduksjonsinnlegg Isiflo 40 x 32
  ('2562844', '50x40 mm'), -- Reduksjonsinnlegg Isiflo 50 x 40
  ('2561178', '63x50 mm'), -- Reduksjonsinnlegg Isiflo 63 x 50
  ('2562434', '32 mm'), -- T-rør m/3 kpl. Isiflo 32
  ('2562439', '40 mm'), -- T-rør m/3 kpl. Isiflo 40
  ('2562444', '50 mm'), -- T-rør m/3 kpl. Isiflo 50
  ('2561173', '63 mm'), -- T-rør m/3 kpl. Isiflo 63
  ('2561534', '32 mm'), -- Tippunion Isiflo 32 x 3/4"
  ('2561459', '75 mm'), -- Tippunion Isiflo 75 x 2.1/2-2"
  ('2538527', '75 mm'), -- Tippunion iJoint 75-2 1/2"PN16
  ('2351824', '110 mm'), -- Bend 110 mm 11° PVC m/1 muffe
  ('2351849', '110 mm'), -- Bend 110 mm 90° PVC m/1 muffe
  ('2351859', '160 mm'), -- Bend 160 mm 22° PVC m/1 muffe
  ('2351864', '160 mm'), -- Bend 160 mm 30° PVC m/1 muffe
  ('2350449', '110 mm'), -- Trykkrør 110 mm PVC PN12,5
  ('2350459', '160 mm'), -- Trykkrør 160 mm PVC PN12,5
  ('2350494', '315 mm'), -- Trykkrør 315 mm PVC PN12,5
  ('3025867', '110 mm'), -- Kabelbend 110 mm 15° R2000 rød
  ('3025889', '75 mm'), -- Kabelbend 75 mm 30° R600 rød
  ('3025861', '110 mm'), -- Kabelrør 110 mm gul PP
  ('3026021', '110 mm'), -- Kabelrør 110 mm kveil rød DV
  ('3025856', '110 mm'), -- Kabelrør 110 mm rød PP
  ('3025863', '160 mm'), -- Kabelrør 160 mm rød PP
  ('3026035', '3*40 mm'), -- Kabelrør 3*40 mm gul DL (trommel)
  ('3110119', '33/40 mm'), -- Kabelrør 33/40 mm gul GL à 150 m (kveil)
  ('3025854', '75 mm'), -- Kabelrør 75 mm rød PP
  ('2215329', '110 mm'), -- Bend 110x15° sort Wafix PP
  ('2215332', '110 mm'), -- Bend 110x30° sort Wafix PP
  ('2215334', '110 mm'), -- Bend 110x45° sort Wafix PP
  ('2215338', '110 mm'), -- Bend 110x88,5° sort Wafix PP
  ('2214011', '90 mm'), -- Bend 15° 90 mm Wafix PP
  ('2214012', '90 mm'), -- Bend 30° 90 mm Wafix PP
  ('2215331', '75 mm'), -- Bend 75x30° sort Wafix PP
  ('2215333', '75 mm'), -- Bend 75x45° sort Wafix PP
  ('2215337', '75 mm'), -- Bend 75x88,5° sort Wafix PP
  ('2214837', '90 mm'), -- Bend 90 mm x 45° PP Wafix sort
  ('2215328', '75 mm'), -- Bend sort 75x15° Wafix PP
  ('2214502', '32 mm'), -- Dobbeltmuffe hvit 32 Wafix PP
  ('2215324', '75 mm'), -- Dobbeltmuffe sort 75 mm Wafix PP
  ('2215343', '75 mm'), -- Grenrør 75/75x45° sort Wafix PP
  ('2214845', '90 mm'), -- Løpemuffe 90 mm PP Wafix sort
  ('2215358', '110/75 mm'), -- Reduksjon 110/75 mm sort Wafix
  ('2215327', '110 mm'), -- Løpemuffe 110 mm PP Wafix sort
  ('2215365', '110 mm'), -- Ters f/muffe 110 mm sort Wafix
  ('5020108', '1 1/2" R'), -- Albue messing 1 1/2" R
  ('5020107', '1 1/4" R'), -- Albue messing 1 1/4" R
  ('5020106', '1" R'), -- Albue messing 1" R
  ('5020105', '3/4" R'), -- Albue messing 3/4" R
  ('5020378', '1 1/2" R'), -- Ansatsnippel messing 1 1/2" R
  ('5020377', '1 1/4" R'), -- Ansatsnippel messing 1 1/4" R
  ('5020376', '1" R'), -- Ansatsnippel messing 1" R
  ('5020379', '2" R'), -- Ansatsnippel messing 2" R
  ('5020375', '3/4" R'), -- Ansatsnippel messing 3/4" R
  ('5020158', '1 1/2" R'), -- Kappe messing 1 1/2" R
  ('5020157', '1 1/4" R'), -- Kappe messing 1 1/4" R
  ('5020156', '1" R'), -- Kappe messing 1" R
  ('5020259', '2" R'), -- Kappe messing 2" R
  ('5020255', '3/4" R'), -- Kappe messing 3/4" R
  ('5020298', '1 1/2" R'), -- Muffe messing 1 1/2" R
  ('5020297', '1 1/4" R'), -- Muffe messing 1 1/4" R
  ('5020296', '1" R'), -- Muffe messing 1" R
  ('5020299', '2" R'), -- Muffe messing 2" R
  ('5020295', '3/4" R'), -- Muffe messing 3/4" R
  ('5020338', '1 1/2" R'), -- Nippelmuffe messing 1 1/2" R
  ('5020337', '1 1/4" R'), -- Nippelmuffe messing 1 1/4" R
  ('5020363', '1"x1 1/4"'), -- Nippelmuffe messing 1"x1 1/4"
  ('5020335', '3/4" R'), -- Nippelmuffe messing 3/4" R
  ('5020404', '1 1/2"x 1"'), -- Overgang ansatsnippel 1 1/2"x 1"
  ('5020403', '1 1/2"x 3/4"'), -- Overgang ansatsnippel 1 1/2"x 3/4"
  ('5020405', '1 1/2"x1 1/4"'), -- Overgang ansatsnippel 1 1/2"x1 1/4"
  ('5020401', '1 1/4"x 3/4"'), -- Overgang ansatsnippel 1 1/4"x 3/4"
  ('5020398', '1"x 1/2"'), -- Overgang ansatsnippel 1"x 1/2"
  ('5020399', '1"x 3/4"'), -- Overgang ansatsnippel 1"x 3/4"
  ('5020406', '2"x 1"'), -- Overgang ansatsnippel 2"x 1"
  ('5020408', '2"x1 1/2"'), -- Overgang ansatsnippel 2"x1 1/2"
  ('5020407', '2"x1 1/4"'), -- Overgang ansatsnippel 2"x1 1/4"
  ('5020397', '3/4"x 1/2"'), -- Overgang ansatsnippel 3/4"x 1/2"
  ('5020325', '1 1/2" R x 1 1/4" R'), -- Overgangsmuffe 1 1/2" R x 1 1/4" R
  ('5020324', '1 1/2" R x 1" R'), -- Overgangsmuffe 1 1/2" R x 1" R
  ('5020323', '1 1/4" R x 1" R'), -- Overgangsmuffe 1 1/4" R x 1" R
  ('5020322', '1 1/4" R x 3/4" R'), -- Overgangsmuffe 1 1/4" R x 3/4" R
  ('5020321', '1" R x 3/4" R'), -- Overgangsmuffe 1" R x 3/4" R
  ('5020327', '2" R x 1 1/2" R'), -- Overgangsmuffe 2" R x 1 1/2" R
  ('5020326', '2" R x 1 1/4" R'), -- Overgangsmuffe 2" R x 1 1/4" R
  ('5020439', '1 1/2"x 1"'), -- Overgangsnippel 1 1/2"x 1"
  ('5020438', '1 1/2"x 3/4"'), -- Overgangsnippel 1 1/2"x 3/4"
  ('5020435', '1 1/4"x 3/4"'), -- Overgangsnippel 1 1/4"x 3/4"
  ('5020446', '2 1/2"x 2"'), -- Overgangsnippel 2 1/2"x 2"
  ('5020442', '2"x 1"'), -- Overgangsnippel 2"x 1"
  ('5020444', '2"x1 1/2"'), -- Overgangsnippel 2"x1 1/2"
  ('5020443', '2"x1 1/4"'), -- Overgangsnippel 2"x1 1/4"
  ('5020429', '3/4"x 1/2"'), -- Overgangsnippel 3/4"x 1/2"
  ('5020488', '1 1/2" R'), -- Plugg messing 1 1/2" R
  ('5020487', '1 1/4" R'), -- Plugg messing 1 1/4" R
  ('5020486', '1" R'), -- Plugg messing 1" R
  ('5020485', '3/4" R'), -- Plugg messing 3/4" R
  ('5020507', '1 1/4" R'), -- T-rør messing 1 1/4" R
  ('5020509', '2" R'), -- T-rør messing 2" R
  ('5020109', '2" R'), -- Albue messing 2" R
  ('5020336', '1" R'), -- Nippelmuffe messing 1" R
  ('5020362', '1"x 3/4"'), -- Nippelmuffe messing 1"x 3/4"
  ('5020433', '1"x 3/4"'), -- Overgangsnippel 1"x 3/4"
  ('5020436', '1 1/4"x 1"'), -- Overgangsnippel 1 1/4"x 1"
  ('5020441', '1 1/2"x1 1/4"'), -- Overgangsnippel 1 1/2"x1 1/4"
  ('5020489', '2" R'), -- Plugg messing 2" R
  ('3326979', '110 mm'), -- Anboringsklammer 110 x 1" AVK
  ('3326993', '160 mm'), -- Anboringsklammer 160 x 1" AVK
  ('3327003', '160 mm'), -- Anboringsklammer 160 x 2" AVK
  ('3326956', '63 mm'), -- Anboringsklammer 63 x 1.1/2" AVK
  ('3326959', '75 mm'), -- Anboringsklammer 75 x 1" AVK
  ('3326969', '90 mm'), -- Anboringsklammer 90 x 1" AVK
  ('2041008', 'DN100'), -- Blindflens (X), DN100 PN10/16
  ('5577709', 'DN100'), -- Brannventil DN100 mm
  ('2041919', '100 mm'), -- Flense t-rør 100 duktilt
  ('2041929', '150 mm'), -- Flense t-rør 150 duktilt
  ('5600916', '1 1/2"'), -- Kuleventil 1 1/2" avstengingsfri, m/hendel
  ('5600912', '1"'), -- Kuleventil 1" avstengingsfri, m/hendel
  ('5635613', '150 mm'), -- Mellomring 150 - 1.1/2" S-1450
  ('5636684', 'DN200'), -- Mellomring, DN200
  ('2071606', 'DN100'), -- Muffesikring, DN100/Ø110
  ('5510839', '100/150 mm'), -- Nøkkeltopp høyre 100/150 AVK
  ('5502009', '100-150 mm'), -- Ratt 100-150 for sluseventil
  ('5513622', 'DN50'), -- Sluseventil DN50 epoxy PN16
  ('5510039', 'DN100'), -- Sluseventil, DN100, HL, PN16
  ('1901375', 'DN150/168,3'), -- Sveiseflens plan DN150/168,3
  ('2070136', '46x32 mm'), -- Tippunion ZAK 46x32 mm
  ('5508676', 'DN100'), -- Ventil-X, DN100, HL, PN16
  ('2189315', '1600x1000 mm'), -- Kjegle 1600x1000 mm Premod
  ('2181317', '1200x650x600 mm'), -- Kjegle IG-T 1200x650x600 mm
  ('2108392', '150 mm'), -- Kumgjennomføring 150 mm F-930
  ('2108506', '105-175 mm'), -- Kumgjennomføring 911 OD105-175
  ('2108406', '110 mm'), -- Kumgjennomføring F910 110
  ('2108413', '160 mm'), -- Kumgjennomføring F910 160
  ('2108416', '200 mm'), -- Kumgjennomføring F910 200
  ('2108423', '250 mm'), -- Kumgjennomføring F910 250
  ('2108428', '400 mm'), -- Kumgjennomføring F910 400
  ('2108509', '200-280 mm'), -- Kumgjennomføring F911 200-280
  ('3237163', '315 mm'), -- Kumlokk og ramme Ø315 D400
  ('3237651', '650 mm'), -- Kumlokk og ramme Ø650 flytende D400
  ('2181292', '1200x300 mm'), -- Kumring IG-T 1200x300 mm
  ('2181298', '1600x300 mm'), -- Kumring IG-T 1600x300 mm
  ('2181299', '1600x500 mm'), -- Kumring IG-T 1600x500 mm
  ('2181303', '2000x500 mm'), -- Kumring IG-T 2000x500 mm
  ('3300513', '650/640 mm'), -- Kuppelrist 650/640 lav
  ('3300732', '400 mm'), -- Rennestens ramme/rist, for Ø400
  ('3302402', '650 mm'), -- Ristlokk URL 650 (NSRL)
  ('3222705', '110x315 mm'), -- Spyle-/inspeksjonskum 110x315 rettløp
  ('3222723', '160x315 mm'), -- Spyle-/inspeksjonskum 160x315 høy/ven
  ('3222269', '315 mm'), -- Spylekum dobbel gren PE 315
  ('9821417', '650 mm'), -- Støttering, Ø650 mm
  ('3356834', '315x375 mm'), -- Teleskoprør 315x375 mm
  ('3220697', '160 mm'), -- Teleskoptopp 160 mm rundt lokk
  ('2182009', '1600 mm') -- Pakning GLI 1600 for betongkumring
) as d(sku, dimensjon)
where t.sku = d.sku
  and (t.dimension is null or btrim(t.dimension) = '');

-- ══════════════════════════════════════════════════════════════════════
-- 20261015130000_fem_fra_hylla.sql
-- ══════════════════════════════════════════════════════════════════════

-- Fem varer som står på hylla med Dahl-etikett, men mangla i tellelista frå
-- januar. Namn og varenummer er lesne av hylleetikettane, 15.10.2026. Ingen
-- pris på etikettane, så prisane står tomme til neste prisimport eller til
-- kontoret legg dei inn – kunden ser «–». Dimensjonen står både i namnet og i
-- eige felt, som på resten av katalogen.
--
-- Same runde: bakkekrana 3383324 har ikkje hatt dimensjon. Etiketten seier
-- DN 32/40.
--
-- Ligg varenummeret der frå før, skjer ingenting ved omkøyring. Blir ei vare
-- sletta, kjem ho att neste gong setup-fila blir køyrd – slå ho heller av.

drop table if exists _fem_fra_hylla;
create temporary table _fem_fra_hylla (kategori text, name text, dimension text, sku text, qr_slug text, sort_order integer);

insert into _fem_fra_hylla (kategori, name, dimension, sku, qr_slug, sort_order) values
  ('Diverse', 'Gjengesnor Loctite 55 150 m', null, '9511512', 'gjengesnor-loctite-55-150-m', 108),
  ('Diverse', 'Rørskjøt fiberrør DBS 12 mm', null, '3113765', 'rorskjot-fiberror-dbs-12-mm', 109),
  ('Ventiler og vannverk', 'Slusekran sterk m/ratt 1 1/2" messing', '1 1/2"', '5504234', 'slusekran-sterk-m-ratt-1-1-2-messing', 127),
  ('PE-deler', 'T-rør 20 mm PRK', '20 mm', '2511224', 't-ror-20-mm-prk', 113),
  ('PE-deler', 'T-rør 25 mm PRK', '25 mm', '2511229', 't-ror-25-mm-prk', 114);

insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
select
  (select id from public.pipe_categories c where c.name = t.kategori),
  t.name, t.dimension, t.sku, t.qr_slug, 'stk', null, null, 0, 0, t.sort_order
from _fem_fra_hylla t
where not exists (select 1 from public.pipe_types p where p.sku = t.sku)
on conflict do nothing;

drop table _fem_fra_hylla;

update public.pipe_types
set dimension = 'DN32/40'
where sku = '3383324'
  and (dimension is null or btrim(dimension) = '');

-- ══════════════════════════════════════════════════════════════════════
-- 20261015140000_dimensjon_resten.sql
-- ══════════════════════════════════════════════════════════════════════

-- Dimensjon på dei siste varene som har mål i namnet. 20261015120000 hoppa
-- over heile Diverse, men rørskjøtane har rørdimensjonen, boltar, stag og
-- skruer M-målet, og spindelforlengarane lengda. Står igjen utan: mengder og
-- typar som ikkje er mål – 400 g, 150 m, 500 m kobbertråd, ZAK46 og dei to
-- teleskopiske spindelforlengarane utan mål på etiketten.
--
-- Berre der feltet er tomt, så ei omkøyring eller ein dimensjon kontoret har
-- sett, ikkje blir skriven over.

update public.pipe_types t
set dimension = d.dimensjon
from (values
  ('3113765', '12 mm'), -- Rørskjøt fiberrør DBS 12 mm
  ('3113766', '14 mm'), -- Rørskjøt fiberrør DBS 14 mm
  ('3521713', 'M16x130'), -- Boltesett M16x130 VZ kval. 8.8 (eske)
  ('3521005', 'M20x75'), -- Boltesett M20x75 VZ kval. 8.8 (eske)
  ('3476769', 'M12 x 1000 mm'), -- Gjengestag M12 x 1000 mm VZ 8.8
  ('3521354', 'M16 x 60'), -- Sekskantskrue syrefast M16 x 60 A4
  ('3351033', '97-165 cm'), -- Spindelforlenger XO 97-165 cm
  ('3351032', '147-266 cm') -- Spindelforlenger XO 147-266 cm
) as d(sku, dimensjon)
where t.sku = d.sku
  and (t.dimension is null or btrim(t.dimension) = '');

-- ══════════════════════════════════════════════════════════════════════
-- 20261019100000_prishopp.sql
-- ══════════════════════════════════════════════════════════════════════

-- Prishopp: justeringar oppå påslaget, med spor.
--
-- Salsprisen var innkjøpspris × påslag. Når kronen svingar, vil kontoret heve
-- eller senke alle prisane med nokre prosent – utan å røre påslaget, som er
-- den faste avansen. Og dei vil i ettertid kunne sjå kor mykje over Dahl-prisen
-- dei ligg, og kvifor.
--
--   pris = innkjøpspris × (1 + påslag) × prishopp_faktor
--
-- prishopp_faktor er alle hoppa sidan siste prisliste ganga saman: +5 % og så
-- −2 % gir 1,05 × 0,98 = 1,029. Ei ny prisliste frå Dahl har alt den nye
-- valutaen i seg, så importen set faktoren tilbake til 1 på varene som fekk ny
-- innkjøpspris. Ei vare som var med i lista til uendra pris («bekreft»), blir
-- ikkje rekna om – same regel som før – og beheld då hoppet sitt òg.
--
-- pipe_prishendingar er sporet: kvar import, kvar påslagskøyring og kvart hopp,
-- med prosent, grunn, utval og kor mange varer det gjaldt. Revisjonssporet har
-- framleis kvar enkelt prisendring; dette er det samla biletet.
--
-- Må tole å bli køyrd om att: supabase-setup.sql blir limt inn på nytt kvar
-- gong det kjem ei ny migrasjon.

alter table public.pipe_types
  add column if not exists prishopp_faktor numeric not null default 1;

comment on column public.pipe_types.prishopp_faktor is
  'Prishopp sidan siste prisliste, ganga saman (1 = ingen). Pris = innkjøp × (1 + påslag) × faktor.';

create table if not exists public.pipe_prishendingar (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  created_by_name text,
  -- import: ny prisliste frå Dahl. paaslag: «Oppdater prisene». hopp: prishopp.
  slag text not null check (slag in ('import', 'paaslag', 'hopp')),
  -- Påslaget for import og paaslag, hoppet for hopp
  prosent numeric,
  grunn text,
  category_id uuid references public.pipe_categories(id) on delete set null,
  -- Namnet slik det var då, så sporet står sjølv om gruppa blir omdøypt
  kategori_namn text,
  avrunding numeric,
  antall integer not null default 0
);

create index if not exists idx_pipe_prishendingar_tid on public.pipe_prishendingar (created_at desc);

alter table public.pipe_prishendingar enable row level security;

drop policy if exists "pipe_prishendingar les" on public.pipe_prishendingar;
create policy "pipe_prishendingar les" on public.pipe_prishendingar
  for select to authenticated using (public.hm_er_kontor());

-- Berre funksjonane under skriv. Eit spor ein kan rette i, er ikkje eit spor.
revoke all on public.pipe_prishendingar from public, anon, authenticated;
grant select on public.pipe_prishendingar to authenticated;

create or replace function public.pipe_prishending(
  p_slag text, p_prosent numeric, p_grunn text, p_category_id uuid, p_avrunding numeric, p_antall integer
)
returns void
language sql
security definer
set search_path = public
as $$
  insert into public.pipe_prishendingar (created_by_name, slag, prosent, grunn, category_id, kategori_namn, avrunding, antall)
  values (
    coalesce(public.hm_mitt_namn(), 'System'),
    p_slag, p_prosent, nullif(btrim(coalesce(p_grunn, '')), ''), p_category_id,
    (select name from public.pipe_categories where id = p_category_id),
    p_avrunding, coalesce(p_antall, 0)
  );
$$;

-- Berre for funksjonane i denne fila
revoke all on function public.pipe_prishending(text, numeric, text, uuid, numeric, integer) from public, anon, authenticated;

-- ============================================================================
--  Prishopp
--
--  p_prosent      +5 = fem prosent opp, −2 = to prosent ned
--  p_grunn        kvifor – står i sporet
--  p_category_id  avgrens til éi varegruppe, null = alle
--  p_round_to     rund av til nærmaste (1 = heile kroner)
--
--  Ei vare som fylgjer formelen, blir rekna frå innkjøpsprisen med den nye
--  faktoren, så avrundinga ikkje hopar seg opp hopp for hopp. Ei vare med
--  pris sett for hand – eller utan innkjøpspris – får hoppet på prisen ho har.
--  Returnerer talet på varer som fekk hoppet.
-- ============================================================================
create or replace function public.pipe_prishopp(
  p_prosent numeric,
  p_grunn text,
  p_category_id uuid default null,
  p_round_to numeric default 1
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
  v_round numeric;
  v_paaslag numeric;
  v_f numeric;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_prosent is null or p_prosent = 0 then
    raise exception 'Prishoppet kan ikke være 0 %%';
  end if;
  if p_prosent < -50 or p_prosent > 100 then
    raise exception 'Prishoppet må være mellom -50 og 100 %%';
  end if;
  if nullif(btrim(coalesce(p_grunn, '')), '') is null then
    raise exception 'Skriv hvorfor prisene justeres';
  end if;
  if length(p_grunn) > 200 then
    raise exception 'Grunnen kan være på høyst 200 tegn';
  end if;

  v_round := coalesce(nullif(p_round_to, 0), 1);
  v_f := 1 + p_prosent / 100;
  select coalesce(markup_percent, 0) into v_paaslag from public.pipe_settings where id = 1;
  v_paaslag := coalesce(v_paaslag, 0);

  update public.pipe_types t
  set price = case
        when t.cost_price is not null and (
          t.price is null or exists (
            select 1 from unnest(array[0.01, 1, 5, 10]::numeric[]) r
             where round(t.cost_price * (1 + v_paaslag / 100) * t.prishopp_faktor / r) * r = t.price
          )
        )
          then round(t.cost_price * (1 + v_paaslag / 100) * t.prishopp_faktor * v_f / v_round) * v_round
        when t.price is not null
          then round(t.price * v_f / v_round) * v_round
        else null
      end,
      prishopp_faktor = t.prishopp_faktor * v_f
  where (t.price is not null or t.cost_price is not null)
    and (p_category_id is null or t.category_id = p_category_id);

  get diagnostics v_count = row_count;
  perform public.pipe_prishending('hopp', p_prosent, p_grunn, p_category_id, v_round, v_count);
  return v_count;
end;
$$;

revoke all on function public.pipe_prishopp(numeric, text, uuid, numeric) from public, anon;
grant execute on function public.pipe_prishopp(numeric, text, uuid, numeric) to authenticated;

-- ============================================================================
--  «Oppdater prisene»: som før, men hoppa står. Utan faktoren ville eit nytt
--  påslag stille viska ut kvart prishopp sidan siste prisliste.
-- ============================================================================
create or replace function public.pipe_apply_markup(
  p_percent numeric,
  p_category_id uuid default null,
  p_pipe_type_ids uuid[] default null,
  p_round_to numeric default 1
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
  v_round numeric;
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_percent is null or p_percent < 0 then
    raise exception 'Påslaget må være null eller høyere';
  end if;
  if p_percent > 1000 then
    raise exception 'Påslaget er urimelig høyt';
  end if;

  -- Avrunding til 0 ville gitt divisjon på null lenger nede
  v_round := coalesce(nullif(p_round_to, 0), 1);

  update public.pipe_types
  set price = round((cost_price * (1 + p_percent / 100) * prishopp_faktor) / v_round) * v_round
  where cost_price is not null
    and (p_category_id is null or category_id = p_category_id)
    and (p_pipe_type_ids is null or id = any(p_pipe_type_ids));

  get diagnostics v_count = row_count;
  perform public.pipe_prishending('paaslag', p_percent, null, p_category_id, v_round, v_count);
  return v_count;
end;
$$;

revoke all on function public.pipe_apply_markup(numeric, uuid, uuid[], numeric) from public, anon;
grant execute on function public.pipe_apply_markup(numeric, uuid, uuid[], numeric) to authenticated;

-- ============================================================================
--  Prisimport: som i 20261015100000_prisliste_dato.sql, men ny innkjøpspris
--  nullstiller prishoppet, og importen står i sporet.
-- ============================================================================
create or replace function public.pipe_import_costs(
  p_rows jsonb,
  p_percent numeric,
  p_round_to numeric default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_round numeric;
  v_updated integer;
  v_confirmed integer;
  v_unmatched text[];
begin
  -- Same vakt som dei andre skrivefunksjonane. auth.uid() aleine er ikkje nok:
  -- innlogga og autorisert er to ulike ting når kven som helst kan registrere seg.
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang';
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Ingen varelinjer å importere';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'For mange varelinjer i én import';
  end if;
  if p_percent is null or p_percent < 0 or p_percent > 1000 then
    raise exception 'Ugyldig påslag';
  end if;

  v_round := coalesce(nullif(p_round_to, 0), 1);

  -- Tabellen kan liggje att frå ein eldre versjon utan bekreft-kolonnen
  drop table if exists _pipe_import;
  create temporary table _pipe_import (sku text primary key, cost numeric, bekreft boolean not null default false) on commit drop;

  insert into _pipe_import (sku, cost, bekreft)
  select btrim(r ->> 'sku'), (r ->> 'cost')::numeric, coalesce((r ->> 'bekreft')::boolean, false)
  from jsonb_array_elements(p_rows) r
  where btrim(coalesce(r ->> 'sku', '')) <> ''
    and ((r ->> 'cost')::numeric > 0 or coalesce((r ->> 'bekreft')::boolean, false))
  on conflict (sku) do nothing;

  update public.pipe_types t
  set cost_price = case when i.bekreft then t.cost_price else i.cost end,
      price = case when i.bekreft then t.price else round((i.cost * (1 + p_percent / 100)) / v_round) * v_round end,
      prishopp_faktor = case when i.bekreft then t.prishopp_faktor else 1 end,
      prisliste_dato = now()
  from _pipe_import i
  where btrim(t.sku) = i.sku;

  get diagnostics v_updated = row_count;

  select count(*) into v_confirmed
    from _pipe_import i
   where i.bekreft and exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku);

  -- Varenummer i fila som ikkje finst i katalogen. Grensesnittet tilbyr å
  -- opprette dei, men det skal vere eit eige, medvite val.
  select coalesce(array_agg(i.sku), '{}')
  into v_unmatched
  from _pipe_import i
  where not exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku);

  perform public.pipe_prishending('import', p_percent, null, null, v_round, v_updated - v_confirmed);

  return jsonb_build_object(
    -- «updated» er varene som fekk ny pris, som før; dei stadfesta kjem i tillegg
    'updated', v_updated - v_confirmed,
    'confirmed', v_confirmed,
    'received', (select count(*) from _pipe_import),
    'unmatched', to_jsonb(v_unmatched)
  );
end;
$$;

revoke all on function public.pipe_import_costs(jsonb, numeric, numeric) from public, anon;
grant execute on function public.pipe_import_costs(jsonb, numeric, numeric) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261019110000_avrunding.sql
-- ══════════════════════════════════════════════════════════════════════

-- Avrunding som innstilling, og «alltid opp».
--
-- Avrundinga var eit val i kvar dialog, og vanleg avrunding til næraste. Med
-- 35 % avanse og avrunding til næraste krone kunne ei vare enda under 35 %
-- (85,40 → 85). Kontoret vil ha runde salsprisar som aldri ligg under avansen.
--
--   price_round_to   trinnet: 0,01 (øre), 1, 5 eller 10 kroner
--   price_round_up   true = alltid opp til neste trinn, false = næraste
--
-- Trinnet blir framleis sendt med frå appen (dialogane startar på det lagra);
-- retninga blir lesen her, så ingen funksjonssignatur blir endra og ein eldre
-- app held fram å virke.
--
-- Funksjonane er som i 20261019100000_prishopp.sql. Einaste skilnaden er at
-- avrundinga går gjennom pipe_rund_pris, og at «fylgjer formelen» i
-- prishoppet godtek både næraste og opp.
--
-- Må tole å bli køyrd om att.

alter table public.pipe_settings
  add column if not exists price_round_to numeric not null default 1,
  add column if not exists price_round_up boolean not null default true;

alter table public.pipe_settings drop constraint if exists pipe_settings_price_round_to_check;
alter table public.pipe_settings
  add constraint pipe_settings_price_round_to_check check (price_round_to in (0.01, 1, 5, 10));

comment on column public.pipe_settings.price_round_to is 'Trinnet salsprisen blir runda til: 0,01, 1, 5 eller 10 kr.';
comment on column public.pipe_settings.price_round_up is 'true = alltid opp til neste trinn, så prisen aldri ligg under avansen.';

-- Revisjonssporet skal ha med dei nye felta
drop trigger if exists trg_revisjon_pipe_settings on public.pipe_settings;
create trigger trg_revisjon_pipe_settings
  after update on public.pipe_settings
  for each row execute function public.pipe_revisjon_logg(
    'company_name,org_number,address,phone,email,show_prices,require_phone,require_signature,vat_rate,markup_percent,price_round_to,price_round_up,accept_orders,order_email,payment_terms_days,stock_project_id', 'company_name');

-- Rundar av til trinnet, opp eller til næraste. Trinn 0 eller null = heile kroner.
create or replace function public.pipe_rund_pris(p_verdi numeric, p_steg numeric, p_opp boolean)
returns numeric
language sql
immutable
set search_path = public
as $$
  select case
    when p_verdi is null then null
    when coalesce(p_opp, false) then ceil(p_verdi / coalesce(nullif(p_steg, 0), 1)) * coalesce(nullif(p_steg, 0), 1)
    else round(p_verdi / coalesce(nullif(p_steg, 0), 1)) * coalesce(nullif(p_steg, 0), 1)
  end;
$$;

-- Retninga frå innstillingane. Manglar rada, er det vanleg avrunding som før.
create or replace function public.pipe_rund_opp()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select price_round_up from public.pipe_settings where id = 1), false);
$$;

revoke all on function public.pipe_rund_opp() from public, anon;
grant execute on function public.pipe_rund_opp() to authenticated;

-- ============================================================================
--  Prishopp
--
--  p_prosent      +5 = fem prosent opp, −2 = to prosent ned
--  p_grunn        kvifor – står i sporet
--  p_category_id  avgrens til éi varegruppe, null = alle
--  p_round_to     rund av til nærmaste (1 = heile kroner)
--
--  Ei vare som fylgjer formelen, blir rekna frå innkjøpsprisen med den nye
--  faktoren, så avrundinga ikkje hopar seg opp hopp for hopp. Ei vare med
--  pris sett for hand – eller utan innkjøpspris – får hoppet på prisen ho har.
--  Returnerer talet på varer som fekk hoppet.
-- ============================================================================
create or replace function public.pipe_prishopp(
  p_prosent numeric,
  p_grunn text,
  p_category_id uuid default null,
  p_round_to numeric default 1
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
  v_round numeric;
  v_paaslag numeric;
  v_f numeric;
  v_opp boolean;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_prosent is null or p_prosent = 0 then
    raise exception 'Prishoppet kan ikke være 0 %%';
  end if;
  if p_prosent < -50 or p_prosent > 100 then
    raise exception 'Prishoppet må være mellom -50 og 100 %%';
  end if;
  if nullif(btrim(coalesce(p_grunn, '')), '') is null then
    raise exception 'Skriv hvorfor prisene justeres';
  end if;
  if length(p_grunn) > 200 then
    raise exception 'Grunnen kan være på høyst 200 tegn';
  end if;

  v_round := coalesce(nullif(p_round_to, 0), 1);
  v_f := 1 + p_prosent / 100;
  select coalesce(markup_percent, 0) into v_paaslag from public.pipe_settings where id = 1;
  v_paaslag := coalesce(v_paaslag, 0);
  v_opp := public.pipe_rund_opp();

  update public.pipe_types t
  set price = case
        when t.cost_price is not null and (
          t.price is null or exists (
            select 1 from unnest(array[0.01, 1, 5, 10]::numeric[]) r
             where t.price in (round(t.cost_price * (1 + v_paaslag / 100) * t.prishopp_faktor / r) * r, ceil(t.cost_price * (1 + v_paaslag / 100) * t.prishopp_faktor / r) * r)
          )
        )
          then public.pipe_rund_pris(t.cost_price * (1 + v_paaslag / 100) * t.prishopp_faktor * v_f, v_round, v_opp)
        when t.price is not null
          then public.pipe_rund_pris(t.price * v_f, v_round, v_opp)
        else null
      end,
      prishopp_faktor = t.prishopp_faktor * v_f
  where (t.price is not null or t.cost_price is not null)
    and (p_category_id is null or t.category_id = p_category_id);

  get diagnostics v_count = row_count;
  perform public.pipe_prishending('hopp', p_prosent, p_grunn, p_category_id, v_round, v_count);
  return v_count;
end;
$$;

revoke all on function public.pipe_prishopp(numeric, text, uuid, numeric) from public, anon;
grant execute on function public.pipe_prishopp(numeric, text, uuid, numeric) to authenticated;

-- ============================================================================
--  «Oppdater prisene»: som før, men hoppa står. Utan faktoren ville eit nytt
--  påslag stille viska ut kvart prishopp sidan siste prisliste.
-- ============================================================================
create or replace function public.pipe_apply_markup(
  p_percent numeric,
  p_category_id uuid default null,
  p_pipe_type_ids uuid[] default null,
  p_round_to numeric default 1
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
  v_round numeric;
  v_opp boolean := public.pipe_rund_opp();
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_percent is null or p_percent < 0 then
    raise exception 'Påslaget må være null eller høyere';
  end if;
  if p_percent > 1000 then
    raise exception 'Påslaget er urimelig høyt';
  end if;

  -- Avrunding til 0 ville gitt divisjon på null lenger nede
  v_round := coalesce(nullif(p_round_to, 0), 1);

  update public.pipe_types
  set price = public.pipe_rund_pris(cost_price * (1 + p_percent / 100) * prishopp_faktor, v_round, v_opp)
  where cost_price is not null
    and (p_category_id is null or category_id = p_category_id)
    and (p_pipe_type_ids is null or id = any(p_pipe_type_ids));

  get diagnostics v_count = row_count;
  perform public.pipe_prishending('paaslag', p_percent, null, p_category_id, v_round, v_count);
  return v_count;
end;
$$;

revoke all on function public.pipe_apply_markup(numeric, uuid, uuid[], numeric) from public, anon;
grant execute on function public.pipe_apply_markup(numeric, uuid, uuid[], numeric) to authenticated;

-- ============================================================================
--  Prisimport: som i 20261015100000_prisliste_dato.sql, men ny innkjøpspris
--  nullstiller prishoppet, og importen står i sporet.
-- ============================================================================
create or replace function public.pipe_import_costs(
  p_rows jsonb,
  p_percent numeric,
  p_round_to numeric default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_round numeric;
  v_updated integer;
  v_confirmed integer;
  v_unmatched text[];
  v_opp boolean := public.pipe_rund_opp();
begin
  -- Same vakt som dei andre skrivefunksjonane. auth.uid() aleine er ikkje nok:
  -- innlogga og autorisert er to ulike ting når kven som helst kan registrere seg.
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang';
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Ingen varelinjer å importere';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'For mange varelinjer i én import';
  end if;
  if p_percent is null or p_percent < 0 or p_percent > 1000 then
    raise exception 'Ugyldig påslag';
  end if;

  v_round := coalesce(nullif(p_round_to, 0), 1);

  -- Tabellen kan liggje att frå ein eldre versjon utan bekreft-kolonnen
  drop table if exists _pipe_import;
  create temporary table _pipe_import (sku text primary key, cost numeric, bekreft boolean not null default false) on commit drop;

  insert into _pipe_import (sku, cost, bekreft)
  select btrim(r ->> 'sku'), (r ->> 'cost')::numeric, coalesce((r ->> 'bekreft')::boolean, false)
  from jsonb_array_elements(p_rows) r
  where btrim(coalesce(r ->> 'sku', '')) <> ''
    and ((r ->> 'cost')::numeric > 0 or coalesce((r ->> 'bekreft')::boolean, false))
  on conflict (sku) do nothing;

  update public.pipe_types t
  set cost_price = case when i.bekreft then t.cost_price else i.cost end,
      price = case when i.bekreft then t.price else public.pipe_rund_pris(i.cost * (1 + p_percent / 100), v_round, v_opp) end,
      prishopp_faktor = case when i.bekreft then t.prishopp_faktor else 1 end,
      prisliste_dato = now()
  from _pipe_import i
  where btrim(t.sku) = i.sku;

  get diagnostics v_updated = row_count;

  select count(*) into v_confirmed
    from _pipe_import i
   where i.bekreft and exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku);

  -- Varenummer i fila som ikkje finst i katalogen. Grensesnittet tilbyr å
  -- opprette dei, men det skal vere eit eige, medvite val.
  select coalesce(array_agg(i.sku), '{}')
  into v_unmatched
  from _pipe_import i
  where not exists (select 1 from public.pipe_types t where btrim(t.sku) = i.sku);

  perform public.pipe_prishending('import', p_percent, null, null, v_round, v_updated - v_confirmed);

  return jsonb_build_object(
    -- «updated» er varene som fekk ny pris, som før; dei stadfesta kjem i tillegg
    'updated', v_updated - v_confirmed,
    'confirmed', v_confirmed,
    'received', (select count(*) from _pipe_import),
    'unmatched', to_jsonb(v_unmatched)
  );
end;
$$;

revoke all on function public.pipe_import_costs(jsonb, numeric, numeric) from public, anon;
grant execute on function public.pipe_import_costs(jsonb, numeric, numeric) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261019120000_ingen_kontorepost.sql
-- ══════════════════════════════════════════════════════════════════════

-- Bestilling for henting: ingen e-post til kontoret (19.10.2026).
--
-- Kvar ny bestilling kjem til Innboks (innboks/kilder/rorlager.sql) som ei
-- hentebestilling som krev handling, og kontoret får ho der, med varsel på
-- telefon og PC og i morgonoppsummeringa. Den eigne e-posten herifrå
-- («kontor») blir difor ikkje kravd lenger. Kunden får kvitteringa, «klar» og
-- «avvist» som før.
--
-- Funksjonen er elles som i 20260924100200_bestilling_epost.sql, og
-- forklaringane på låsane og taka står der. pipe_settings.order_email står att
-- i basen, men blir ikkje lesen lenger.

create or replace function public.pipe_email_claim(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.pipe_orders;
  v_settings public.pipe_settings;
  v_customer text;
  v_due text[] := array[]::text[];
  v_type text;
  v_emails jsonb := '[]'::jsonb;
begin
  select * into v_order from public.pipe_orders where id = p_order_id for update;
  if not found or v_order.kind <> 'bestilling' then
    return jsonb_build_object('emails', '[]'::jsonb);
  end if;

  select * into v_settings from public.pipe_settings where id = 1;
  v_customer := lower(v_order.customer_email);

  -- Berre ferske e-postar.
  if v_order.created_at > now() - interval '24 hours' then
    v_due := v_due || 'kvittering'::text;
  end if;
  if v_order.status = 'behandlet' and v_order.stock_drawn_at > now() - interval '24 hours' then
    v_due := v_due || 'klar'::text;
  end if;
  if v_order.status = 'avvist' and v_order.handled_at > now() - interval '24 hours' then
    v_due := v_due || 'avvist'::text;
  end if;

  -- Låsen mot kappløp mellom ulike bestillingar.
  perform pg_advisory_xact_lock(hashtext('pipe_email_claim'));

  foreach v_type in array v_due loop
    -- Ein lås ingen kjem til å sleppe.
    delete from public.pipe_order_emails
     where order_id = p_order_id and type = v_type
       and sent_at is null and claimed_at < now() - interval '15 minutes';

    continue when exists (
      select 1 from public.pipe_order_emails where order_id = p_order_id and type = v_type
    );

    -- Døgntaket: under gratisgrensa hos Resend på 100.
    exit when (
      select count(*) from public.pipe_order_emails where claimed_at > now() - interval '24 hours'
    ) >= 90;

    -- Taket per mottakar. Kontorvarsel frå før denne fila tel ikkje.
    continue when (
      select count(*) from public.pipe_order_emails
       where recipient = v_customer and type <> 'kontor' and claimed_at > now() - interval '24 hours'
    ) >= 10;

    insert into public.pipe_order_emails (order_id, type, recipient)
    values (p_order_id, v_type, v_customer)
    on conflict (order_id, type) do nothing;

    if found then
      v_emails := v_emails || jsonb_build_object('type', v_type, 'to', v_customer);
    end if;
  end loop;

  if jsonb_array_length(v_emails) = 0 then
    return jsonb_build_object('emails', v_emails);
  end if;

  return jsonb_build_object(
    'emails', v_emails,
    'order', jsonb_build_object(
      'id', v_order.id,
      'order_number', v_order.order_number,
      'created_at', v_order.created_at,
      'status', v_order.status,
      'pickup_date', v_order.pickup_date,
      'pickup_now', v_order.pickup_now,
      'customer_type', v_order.customer_type,
      'customer_name', v_order.customer_name,
      'customer_email', v_order.customer_email,
      'customer_phone', v_order.customer_phone,
      'company', v_order.company,
      'org_number', v_order.org_number,
      'billing_address', v_order.billing_address,
      'comment', v_order.comment,
      'customer_message', v_order.customer_message,
      'total', v_order.total
    ),
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', l.name, 'dimension', l.dimension, 'sku', l.sku, 'unit', l.unit,
        'quantity', l.quantity, 'unit_price', l.unit_price, 'line_total', l.line_total,
        'stock', t.stock
      ) order by l.sort_order)
      from public.pipe_order_lines l
      left join public.pipe_types t on t.id = l.pipe_type_id
      where l.order_id = p_order_id
    ), '[]'::jsonb),
    'company', jsonb_build_object(
      'name', v_settings.company_name,
      'org_number', v_settings.org_number,
      'address', v_settings.address,
      'phone', v_settings.phone,
      'email', v_settings.email,
      'pickup_note', v_settings.pickup_note,
      'vat_rate', v_settings.vat_rate,
      'payment_terms_days', v_settings.payment_terms_days
    )
  );
end;
$$;

revoke all on function public.pipe_email_claim(uuid) from public, anon, authenticated;
grant execute on function public.pipe_email_claim(uuid) to service_role;

-- ══════════════════════════════════════════════════════════════════════
-- 20261019130000_standard_varselgrense.sql
-- ══════════════════════════════════════════════════════════════════════

-- Standard varselgrense: «Snart tomt» for varer utan eiga grense.
--
-- Nesten ingen varer har varselgrense, så statusen «Snart tomt» kom aldri.
-- No gjeld ei standardgrense per eining – éi for stk og éi for meter – for
-- alle varer der grensa er 0. Ei vare med eiga grense brukar framleis si.
--
-- Standardgrensa styrer berre statusen og talet «Snart tomme». «Tomme» og
-- innkjøpsforslaga tel framleis berre varer med eiga grense: dei 156 varene
-- frå Dahl-lista som aldri er tekne inn, står på 0 og skal ikkje bli støy.
--
-- Ikkje i pipe_public_settings: kundeflyten treng dei ikkje.
--
-- Må tole å bli køyrd om att.

alter table public.pipe_settings
  add column if not exists low_stock_default_stk numeric not null default 2,
  add column if not exists low_stock_default_m numeric not null default 10;

alter table public.pipe_settings drop constraint if exists pipe_settings_low_stock_default_check;
alter table public.pipe_settings
  add constraint pipe_settings_low_stock_default_check
  check (low_stock_default_stk >= 0 and low_stock_default_m >= 0);

comment on column public.pipe_settings.low_stock_default_stk is
  'Varselgrense for stk-varer utan eiga grense. 0 = av.';
comment on column public.pipe_settings.low_stock_default_m is
  'Varselgrense for meter-varer utan eiga grense. 0 = av.';

-- Revisjonssporet skal ha med dei nye felta
drop trigger if exists trg_revisjon_pipe_settings on public.pipe_settings;
create trigger trg_revisjon_pipe_settings
  after update on public.pipe_settings
  for each row execute function public.pipe_revisjon_logg(
    'company_name,org_number,address,phone,email,show_prices,require_phone,require_signature,vat_rate,markup_percent,price_round_to,price_round_up,low_stock_default_stk,low_stock_default_m,accept_orders,order_email,payment_terms_days,stock_project_id', 'company_name');

-- ══════════════════════════════════════════════════════════════════════
-- 20261019140000_hylla_oktober.sql
-- ══════════════════════════════════════════════════════════════════════

-- 34 varer som står på hylla med Dahl-etikett, men mangla i appen. Namn,
-- varenummer og eining er lesne av hylleetikettane, 19.10.2026 – same runde
-- som 40 andre etikettar som alt fanst. Ingen pris på etikettane, så prisane
-- står tomme til neste prisimport eller til kontoret legg dei inn – kunden ser
-- «–». Namna følgjer resten av katalogen; dimensjonen står i eige felt.
--
-- X-Stream 3 m har eigne varenummer ved sida av 6 m-røra, som alt finst.
-- 2181002 (toppring 650x500) var smått skrive på biletet – sjekk etiketten.
--
-- Ligg varenummeret der frå før, skjer ingenting ved omkøyring. Blir ei vare
-- sletta, kjem ho att neste gong setup-fila blir køyrd – slå ho heller av.

drop table if exists _hylla_oktober;
create temporary table _hylla_oktober (
  kategori text, name text, dimension text, sku text, qr_slug text, unit text, sort_order integer
);

insert into _hylla_oktober (kategori, name, dimension, sku, qr_slug, unit, sort_order) values
  ('Overvannsrør', 'Overvannsrør X-Stream SN8 3 m', '200 mm', '3100503', 'overvannsror-x-stream-sn8-3-m-200-mm', 'm', 110),
  ('Overvannsrør', 'Overvannsrør X-Stream SN8 3 m', '250 mm', '3100505', 'overvannsror-x-stream-sn8-3-m-250-mm', 'm', 111),
  ('Overvannsrør', 'Overvannsrør X-Stream SN8 3 m', '300 mm', '3100507', 'overvannsror-x-stream-sn8-3-m-300-mm', 'm', 112),
  ('Overvannsrør', 'Overvannsrør X-Stream SN8 3 m', '400 mm', '3100509', 'overvannsror-x-stream-sn8-3-m-400-mm', 'm', 113),
  ('Overvannsrør', 'Overvannsrør X-Stream SN8 3 m', '500 mm', '3100512', 'overvannsror-x-stream-sn8-3-m-500-mm', 'm', 114),
  ('Overvannsrør', 'Overvannsrør X-Stream SN8 3 m', '600 mm', '3100514', 'overvannsror-x-stream-sn8-3-m-600-mm', 'm', 115),
  ('Drensrør', 'Drensrør X-Stream', '150 mm', '3100529', 'drensror-x-stream-150-mm', 'm', 102),
  ('Drensrør', 'Drensrør X-Stream', '200 mm', '3100531', 'drensror-x-stream-200-mm', 'm', 103),
  ('Avløpsrør', 'Avløpsrør PVC', '125 mm', '2251079', 'avlopsror-pvc-125-mm', 'm', 102),
  ('Avløpsrør', 'Avløpsrør PVC', '250 mm', '2251199', 'avlopsror-pvc-250-mm', 'm', 103),
  ('Avløpsrør', 'Avløpsrør PVC', '315 mm', '2251239', 'avlopsror-pvc-315-mm', 'm', 104),
  ('Kabelrør', 'Kabelrør 50 mm rød PP', '50 mm', '3025851', 'kabelror-50-mm-rod-pp', 'stk', 110),
  ('Kabelrør', 'Kabelrør 50 mm kveil rød DV m/trekketråd', '50 mm', '3026001', 'kabelror-50-mm-kveil-rod-dv-m-trekketrad', 'm', 111),
  ('PE trykkrør', 'PE80 SDR11 PN12,5 trykkrør (kveil 25 m)', '32 mm', '2392012', 'pe80-sdr11-pn12-5-trykkror-kveil-25-m-32-mm', 'm', 106),
  ('PE trykkrør', 'PE80 SDR11 PN12,5 trykkrør (kveil 50 m)', '32 mm', '2392013', 'pe80-sdr11-pn12-5-trykkror-kveil-50-m-32-mm', 'm', 107),
  ('PE trykkrør', 'PE80 SDR11 PN10 trykkrør (kveil 300 m)', '32 mm', '2394034', 'pe80-sdr11-pn10-trykkror-kveil-300-m-32-mm', 'm', 108),
  ('PE trykkrør', 'PE80 SDR11 PN10 trykkrør (kveil 150 m)', '40 mm', '2394039', 'pe80-sdr11-pn10-trykkror-kveil-150-m-40-mm', 'm', 109),
  ('PE trykkrør', 'PE80 SDR11 PN10 trykkrør (kveil 150 m)', '50 mm', '2394044', 'pe80-sdr11-pn10-trykkror-kveil-150-m-50-mm', 'm', 110),
  ('PE trykkrør', 'PE80 SDR11 PN10 trykkrør (kveil 150 m)', '63 mm', '2394054', 'pe80-sdr11-pn10-trykkror-kveil-150-m-63-mm', 'm', 111),
  ('Kummer og lokk', 'Lokk betong 650x60 mm', '650x60 mm', '2181203', 'lokk-betong-650x60-mm', 'stk', 127),
  ('Kummer og lokk', 'Kjegle betong 1000x500 mm eksentrisk', '1000x500 mm', '2181103', 'kjegle-betong-1000x500-mm-eksentrisk', 'stk', 128),
  ('Kummer og lokk', 'Toppring betong 650x50 mm', '650x50 mm', '2181133', 'toppring-betong-650x50-mm', 'stk', 129),
  ('Kummer og lokk', 'Toppring betong 650x100 mm', '650x100 mm', '2181136', 'toppring-betong-650x100-mm', 'stk', 130),
  ('Kummer og lokk', 'Toppring betong 650x500 mm', '650x500 mm', '2181002', 'toppring-betong-650x500-mm', 'stk', 131),
  ('Kummer og lokk', 'Kumring betong 1600x1000 mm', '1600x1000 mm', '2181039', 'kumring-betong-1600x1000-mm', 'stk', 132),
  ('Kummer og lokk', 'Kumring betong 1200x1000 mm', '1200x1000 mm', '2181019', 'kumring-betong-1200x1000-mm', 'stk', 133),
  ('Kummer og lokk', 'Kumring betong 1200x500 mm', '1200x500 mm', '2181016', 'kumring-betong-1200x500-mm', 'stk', 134),
  ('Innvendig avløp (Wafix)', 'Bend 90x88° PP', '90 mm', '2202324', 'bend-90x88-pp-90-mm', 'stk', 118),
  ('Innvendig avløp (Wafix)', 'Stakerør m/lokk 90 mm PP', '90 mm', '2204939', 'stakeror-m-lokk-90-mm-pp', 'stk', 119),
  ('Diverse', 'Håndsag universal 22" m/logo', null, '9824942', 'handsag-universal-22-m-logo', 'stk', 110),
  ('Diverse', 'Reparasjonsasfalt bøtte 20 kg', null, '9723352', 'reparasjonsasfalt-botte-20-kg', 'stk', 111),
  ('Diverse', 'Primer spray for reparasjonsasfalt 600 ml', null, '9723356', 'primer-spray-for-reparasjonsasfalt-600-ml', 'stk', 112),
  ('Diverse', 'Spiss spade stor Fiskars', null, '9842502', 'spiss-spade-stor-fiskars', 'stk', 113),
  ('Diverse', 'Halvrund rasp 8" grov m/skaft Sandvik', null, '9823773', 'halvrund-rasp-8-grov-m-skaft-sandvik', 'stk', 114);

insert into public.pipe_types
  (category_id, name, dimension, sku, qr_slug, unit, cost_price, price, stock, low_stock_threshold, sort_order)
select
  (select id from public.pipe_categories c where c.name = t.kategori),
  t.name, t.dimension, t.sku, t.qr_slug, t.unit, null, null, 0, 0, t.sort_order
from _hylla_oktober t
where not exists (select 1 from public.pipe_types p where p.sku = t.sku)
on conflict do nothing;

drop table _hylla_oktober;

-- ══════════════════════════════════════════════════════════════════════
-- 20261028100000_tripletex.sql
-- ══════════════════════════════════════════════════════════════════════

-- Tripletex: eit fakturagrunnlag blir ein ORDRE i Tripletex, med PDF-en ved.
--
-- Same oppsett som i grus-appen (hauge-maskin-grus, docs/superpowers/
-- TRIPLETEX-OVERLEVERING.md), men slankare: ordren har éi linje,
-- «Pris ihht vedlegg», med heile grunnlaget eks. mva, og PDF-en ligg ved og
-- følgjer neste faktura. Kunden kontrollerer mengdene mot vedlegget.
--
-- STÅANDE REGLAR, same som i grus:
--
--   * Ordre, aldri faktura. Eit menneske i Tripletex fakturerer.
--   * Integrasjonen slettar aldri noko i Tripletex.
--   * Bryteren er fra_dato. NULL = av: triggeren legg ingenting i køen, og
--     edge-funksjonen sender ingenting. Berre superadmin kan setje han.
--   * Grunnlag laga før fra_dato kjem aldri i køen, uansett kva nokon trykkjer.
--   * Svarteksten frå Tripletex blir aldri lagra (utviklarvilkåra punkt 2.2.4):
--     siste_feil og vedlegg_feil held berre HTTP-status, feilkode og vår eigen
--     tekst. Det er edge-funksjonen som held den regelen.
--   * Forskjellen mellom «kan finnast» og «finst ikkje» er eit eige ord, aldri
--     ei formulering. Eit panel som må lese ei setning for å vite om det er trygt
--     å sende, går i stykke den dagen nokon skriv om setninga – og prisen er ein
--     dobbel faktura.
--
-- Alt som tek ei rad (ta / utfall) er SECURITY DEFINER og berre for
-- service_role, altså edge-funksjonen tripletex-ordre. Låsinga skjer her, i éi
-- transaksjon med FOR UPDATE, så ho kan prøvast i PGlite
-- (scripts/db-test/tripletex.test.mjs) og ikkje berre stolast på.
--
-- Må tole å bli køyrd om att.


-- ═══════════════════════════════════════════════════════════════════
--  Innstillingane: éi rad
-- ═══════════════════════════════════════════════════════════════════

create table if not exists public.pipe_tripletex_innstilling (
  id boolean primary key default true check (id),
  -- NULL = integrasjonen er AV. Sjå toppen av fila.
  fra_dato date,
  -- Produktnummeret slik kontoret ser det i Tripletex, ikkje den interne id-en.
  -- Edge-funksjonen slår det opp. Tekst: produktnummer kan ha bokstavar.
  produkt_nr text check (produkt_nr is null or length(produkt_nr) between 1 and 50),
  -- Kundenummeret til felleskontoen for interne uttak (ansatte til eigne jobbar)
  felleskunde_nr integer check (felleskunde_nr is null or felleskunde_nr > 0),
  forfall_dagar integer not null default 14 check (forfall_dagar between 0 and 365),
  endret timestamptz,
  endret_av text
);

insert into public.pipe_tripletex_innstilling (id) values (true) on conflict (id) do nothing;

comment on column public.pipe_tripletex_innstilling.fra_dato is
  'NULL = Tripletex er AV. Satt: grunnlag laget fra og med denne datoen blir ordre. Bare superadmin.';

create or replace function public.pipe_tripletex_innstilling_spor()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.id := true;
  new.endret := now();
  new.endret_av := coalesce(auth.jwt() ->> 'email', new.endret_av);
  return new;
end;
$$;

revoke all on function public.pipe_tripletex_innstilling_spor() from public, anon, authenticated;

drop trigger if exists trg_pipe_tripletex_innstilling_spor on public.pipe_tripletex_innstilling;
create trigger trg_pipe_tripletex_innstilling_spor
  before update on public.pipe_tripletex_innstilling
  for each row execute function public.pipe_tripletex_innstilling_spor();


-- ═══════════════════════════════════════════════════════════════════
--  Kundekoplingane: kunden i appen → kundenummer i Tripletex
-- ═══════════════════════════════════════════════════════════════════
--
-- Nøkkelen er den same som fakturafana grupperer på (fakturakunde() i
-- src/lib/fakturakunde.ts). Ei bedrift med org.nr. blir funnen i Tripletex av
-- seg sjølv; denne tabellen er for resten, og eit val kontoret har gjort går
-- føre org.nr.-et. Berre koplingar som har gitt ein ekte kunde i Tripletex blir
-- lagra (pipe_tripletex_hugs_kunde, kalla av edge-funksjonen).

create table if not exists public.pipe_tripletex_kunde (
  kunde_nokkel text primary key check (length(kunde_nokkel) between 1 and 500),
  kundenr integer not null check (kundenr > 0),
  koblet_av text,
  koblet_at timestamptz not null default now()
);


-- ═══════════════════════════════════════════════════════════════════
--  Køen: éi rad per grunnlag
-- ═══════════════════════════════════════════════════════════════════
--
-- invoice_id er UNIK (same grunnlag kan ikkje bli to ordrar), men ikkje
-- primærnøkkel og ikkje cascade: blir grunnlaget sletta, skal rada som hugsar at
-- det finst ein ordre i Tripletex, stå att. Grus-appen gjorde den feilen i
-- første utkast.

create table if not exists public.pipe_tripletex_ko (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid unique references public.pipe_invoices(id) on delete set null,
  grunnlag_nr bigint not null,
  status text not null default 'venter',
  -- Sant når admin har sagt at dette er internt: ordren går på felleskontoen
  intern boolean not null default false,
  forsok integer not null default 0,
  siste_feil text,
  -- Den interne id-en til ordren i Tripletex, ikkje ordrenummeret
  tripletex_ordre_id bigint,
  vedlegg_status text,
  vedlegg_feil text,
  vedlegg_endret timestamptz,
  kontrollert_av text,
  kontrollert_at timestamptz,
  -- Bestillingane grunnlaget hadde, skrive av pipe_delete_invoice FØR dei blir
  -- kopla frå. Er grunnlaget angra etter at ordren fanst, er det berre her ein
  -- kan sjå at eit nytt grunnlag av dei same ville gitt kunden to fakturaer.
  bestilling_ider uuid[],
  opprettet timestamptz not null default now(),
  endret timestamptz not null default now()
);

alter table public.pipe_tripletex_ko drop constraint if exists pipe_tripletex_ko_status_check;
alter table public.pipe_tripletex_ko add constraint pipe_tripletex_ko_status_check check (status in (
  'venter',          -- i kø, ikkje sendt. Send er trygt
  'under_sending',   -- eit kall er hos Tripletex no. Over fem minutt: kallet døydde
  'sendt',           -- ordren finst i Tripletex, id-en står i tripletex_ordre_id
  'mangler_kunde',   -- fann ingen kunde i Tripletex. Ingenting er oppretta
  'feilet',          -- Tripletex avviste. Ingenting er oppretta
  'ukjent_utfall',   -- ordren KAN finnast. Aldri Send før nokon har sett i Tripletex
  'kontrollert',     -- eit menneske har sett ordren i Tripletex. Låst for alltid
  'sletta_grunnlag'  -- grunnlaget er angra før noko kom til Tripletex
));

alter table public.pipe_tripletex_ko drop constraint if exists pipe_tripletex_ko_vedlegg_check;
alter table public.pipe_tripletex_ko add constraint pipe_tripletex_ko_vedlegg_check check (
  vedlegg_status is null or vedlegg_status in (
    'laster_opp',  -- eit kall er hos Tripletex no. Over fem minutt: PDF-en KAN liggje ved
    'lagt_ved',    -- PDF-en ligg på ordren. Blir aldri send igjen
    'feilet',      -- avvist, eller for stor. Ingenting er lagt ved
    'ukjent'       -- tidsavbrot eller 5xx: PDF-en KAN liggje ved
  )
);

create index if not exists idx_pipe_tripletex_ko_utan_grunnlag
  on public.pipe_tripletex_ko (opprettet) where invoice_id is null;

comment on column public.pipe_tripletex_ko.status is
  'venter | under_sending | sendt | mangler_kunde | feilet | ukjent_utfall | kontrollert | sletta_grunnlag. Bare venter, feilet og mangler_kunde kan sendes.';


-- ═══════════════════════════════════════════════════════════════════
--  Tilgang
-- ═══════════════════════════════════════════════════════════════════
--
-- Kontoret les. Ingen skriv direkte i køen: alt går gjennom funksjonane under.
-- Innstillingane kan berre superadmin endre.

alter table public.pipe_tripletex_innstilling enable row level security;
alter table public.pipe_tripletex_kunde enable row level security;
alter table public.pipe_tripletex_ko enable row level security;

revoke all on public.pipe_tripletex_innstilling from public, anon, authenticated;
revoke all on public.pipe_tripletex_kunde from public, anon, authenticated;
revoke all on public.pipe_tripletex_ko from public, anon, authenticated;

grant select, update on public.pipe_tripletex_innstilling to authenticated;
grant select, delete on public.pipe_tripletex_kunde to authenticated;
grant select on public.pipe_tripletex_ko to authenticated;

drop policy if exists "tripletex innstilling les" on public.pipe_tripletex_innstilling;
create policy "tripletex innstilling les" on public.pipe_tripletex_innstilling
  for select to authenticated using (public.hm_er_kontor());

drop policy if exists "tripletex innstilling superadmin" on public.pipe_tripletex_innstilling;
create policy "tripletex innstilling superadmin" on public.pipe_tripletex_innstilling
  for update to authenticated using (public.is_super_admin()) with check (public.is_super_admin());

drop policy if exists "tripletex kunde les" on public.pipe_tripletex_kunde;
create policy "tripletex kunde les" on public.pipe_tripletex_kunde
  for select to authenticated using (public.hm_er_kontor());

drop policy if exists "tripletex kunde fjern" on public.pipe_tripletex_kunde;
create policy "tripletex kunde fjern" on public.pipe_tripletex_kunde
  for delete to authenticated using (public.hm_er_kontor());

drop policy if exists "tripletex ko les" on public.pipe_tripletex_ko;
create policy "tripletex ko les" on public.pipe_tripletex_ko
  for select to authenticated using (public.hm_er_kontor());


-- ═══════════════════════════════════════════════════════════════════
--  Triggeren: nytt grunnlag → rad i køen, i same transaksjon
-- ═══════════════════════════════════════════════════════════════════
--
-- Berre ved INSERT. Grunnlaga som finst frå før, er førte inn i Tripletex for
-- hand og skal aldri sendast – dei er utanfor rekkjevidd same kva bryteren står på.
-- Lukkar nokon fana i sekundet etter, står rada som «venter» med ein Send-knapp.

create or replace function public.pipe_tripletex_ny_ko()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_fra date;
begin
  select fra_dato into v_fra from public.pipe_tripletex_innstilling where id;
  if v_fra is not null and (new.created_at at time zone 'Europe/Oslo')::date >= v_fra then
    insert into public.pipe_tripletex_ko (invoice_id, grunnlag_nr)
    values (new.id, new.invoice_number)
    on conflict (invoice_id) do nothing;
  end if;
  return new;
end;
$$;

revoke all on function public.pipe_tripletex_ny_ko() from public, anon, authenticated;

drop trigger if exists trg_pipe_tripletex_ny_ko on public.pipe_invoices;
create trigger trg_pipe_tripletex_ny_ko
  after insert on public.pipe_invoices
  for each row execute function public.pipe_tripletex_ny_ko();


-- ═══════════════════════════════════════════════════════════════════
--  Angre grunnlaget: hugs bestillingane FØR dei blir kopla frå
-- ═══════════════════════════════════════════════════════════════════
--
-- Som i 20260812090000, pluss éi oppdatering først. Ei rad som aldri kom til
-- Tripletex, blir sletta_grunnlag. Ei rad med ordre står som ho står: ordren
-- finst framleis i Tripletex, og det er eit menneske som rettar han der.

create or replace function public.pipe_delete_invoice(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.hm_har_tilgang() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;

  update public.pipe_tripletex_ko
     set bestilling_ider = array(select o.id from public.pipe_orders o where o.invoice_id = p_id),
         status = case when status in ('venter', 'feilet', 'mangler_kunde') then 'sletta_grunnlag' else status end,
         endret = now()
   where invoice_id = p_id;

  update public.pipe_orders set invoice_id = null where invoice_id = p_id;
  delete from public.pipe_invoices where id = p_id;
end;
$$;

revoke all on function public.pipe_delete_invoice(uuid) from public, anon;
grant execute on function public.pipe_delete_invoice(uuid) to authenticated;


-- ═══════════════════════════════════════════════════════════════════
--  Ta ei rad for sending (edge-funksjonen)
-- ═══════════════════════════════════════════════════════════════════
--
-- Svar (jsonb). «grunn» er det ein maskin les, aldri «melding»:
--   { grunn: "av" }                 fra_dato er NULL
--   { grunn: "ikke satt opp", melding }  produktnummer eller felleskunde manglar
--   { grunn: "ikke i koen" }        grunnlaget er for gammalt, eller laga mens det var av
--   { grunn: "alt sendt", ordre_id }
--   { grunn: "opptatt" }            eit anna kall sender det same no
--   { grunn: "ukjent" }             ordren KAN finnast. Sjå i Tripletex først
--   { grunn: "overlapp", grunnlag } bestillingane stod på eit angra grunnlag som
--                                   har (eller kan ha) ein ordre. Berre med p_overlapp_ok
--   { ko_id, grunnlag_nr, total, ... }  rada er teken (under_sending)

create or replace function public.pipe_tripletex_ta(
  p_invoice_id uuid,
  p_intern boolean default false,
  p_kunde_nokkel text default null,
  p_overlapp_ok boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.pipe_tripletex_innstilling;
  k public.pipe_tripletex_ko;
  inv public.pipe_invoices;
  v_ordrar uuid[];
  v_overlapp bigint[];
begin
  select * into s from public.pipe_tripletex_innstilling where id;
  if s.fra_dato is null then
    return jsonb_build_object('grunn', 'av');
  end if;
  if s.produkt_nr is null then
    return jsonb_build_object('grunn', 'ikke satt opp',
      'melding', 'Produktnummeret for Tripletex mangler under Innstillinger. Ingenting er sendt.');
  end if;
  if p_intern and s.felleskunde_nr is null then
    return jsonb_build_object('grunn', 'ikke satt opp',
      'melding', 'Felleskontoen for interne uttak mangler under Innstillinger. Ingenting er sendt.');
  end if;

  select * into k from public.pipe_tripletex_ko where invoice_id = p_invoice_id for update;
  if not found then
    return jsonb_build_object('grunn', 'ikke i koen');
  end if;

  if k.status = 'under_sending' then
    if k.endret < now() - interval '5 minutes' then
      -- Kallet døydde midt i. Det kan ha nådd Tripletex, så dette er ukjent, og
      -- det seier eit eige ord – ikkje ei setning.
      update public.pipe_tripletex_ko
         set status = 'ukjent_utfall',
             siste_feil = 'Et forsøk stoppet midt i. Ordren kan være opprettet: se i Tripletex.',
             endret = now()
       where id = k.id;
      return jsonb_build_object('grunn', 'ukjent');
    end if;
    return jsonb_build_object('grunn', 'opptatt');
  end if;
  if k.status in ('sendt', 'kontrollert') then
    return jsonb_build_object('grunn', 'alt sendt', 'ordre_id', k.tripletex_ordre_id);
  end if;
  if k.status = 'ukjent_utfall' then
    return jsonb_build_object('grunn', 'ukjent');
  end if;
  -- JA-LISTE: eit statusord ingen har bestemt seg for, blir aldri sendt
  if k.status not in ('venter', 'feilet', 'mangler_kunde') then
    return jsonb_build_object('grunn', 'feil', 'status', k.status);
  end if;

  select * into inv from public.pipe_invoices where id = p_invoice_id;
  select coalesce(array_agg(id), '{}') into v_ordrar from public.pipe_orders where invoice_id = p_invoice_id;

  if not p_overlapp_ok then
    select coalesce(array_agg(distinct g.grunnlag_nr order by g.grunnlag_nr), '{}') into v_overlapp
      from public.pipe_tripletex_ko g
     where g.invoice_id is null
       and g.status in ('sendt', 'kontrollert', 'ukjent_utfall', 'under_sending')
       and g.bestilling_ider && v_ordrar;
    if array_length(v_overlapp, 1) is not null then
      return jsonb_build_object('grunn', 'overlapp', 'grunnlag', to_jsonb(v_overlapp));
    end if;
  end if;

  update public.pipe_tripletex_ko
     set status = 'under_sending', forsok = forsok + 1, intern = coalesce(p_intern, false), endret = now()
   where id = k.id;

  return jsonb_build_object(
    'ko_id', k.id,
    'grunnlag_nr', inv.invoice_number,
    'total', inv.total,
    'periode_fra', inv.period_from,
    'periode_til', inv.period_to,
    'laget', (inv.created_at at time zone 'Europe/Oslo')::date,
    'notat', inv.note,
    'intern', coalesce(p_intern, false),
    -- Org.nr. frå bestillingane, berre siffer. Fleire enn eitt: kunden er ikkje eintydig
    'orgnr', (
      select coalesce(jsonb_agg(distinct n), '[]'::jsonb)
        from (
          select regexp_replace(o.org_number, '\D', '', 'g') as n
            from public.pipe_orders o
           where o.invoice_id = p_invoice_id and o.org_number is not null
        ) x
       where length(n) = 9
    ),
    'kundenr', case
      when coalesce(p_intern, false) then s.felleskunde_nr
      else (select kundenr from public.pipe_tripletex_kunde where kunde_nokkel = p_kunde_nokkel)
    end,
    'produkt_nr', s.produkt_nr,
    'forfall_dagar', s.forfall_dagar
  );
end;
$$;

revoke all on function public.pipe_tripletex_ta(uuid, boolean, text, boolean) from public, anon, authenticated;
grant execute on function public.pipe_tripletex_ta(uuid, boolean, text, boolean) to service_role;


-- ── Utfallet. Berre medan rada står som under_sending ──
--
-- Gir sant når rada blei skriven. Usant: ho stod ikkje lenger som under_sending
-- (eit anna kall tok over etter fem minutt), og ingenting er endra.

create or replace function public.pipe_tripletex_utfall(
  p_ko_id uuid,
  p_status text,
  p_ordre_id bigint default null,
  p_feil text default null
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_status not in ('sendt', 'venter', 'mangler_kunde', 'feilet', 'ukjent_utfall') then
    raise exception 'Ukjent utfall: %', p_status;
  end if;
  if p_status = 'sendt' and (p_ordre_id is null or p_ordre_id <= 0) then
    raise exception 'Sendt krever ordre-id';
  end if;

  update public.pipe_tripletex_ko
     set status = p_status,
         tripletex_ordre_id = coalesce(p_ordre_id, tripletex_ordre_id),
         siste_feil = case when p_status = 'sendt' then null else left(p_feil, 500) end,
         endret = now()
   where id = p_ko_id and status = 'under_sending';
  return found;
end;
$$;

revoke all on function public.pipe_tripletex_utfall(uuid, text, bigint, text) from public, anon, authenticated;
grant execute on function public.pipe_tripletex_utfall(uuid, text, bigint, text) to service_role;


-- ── Ei kopling som har gitt ein ekte kunde i Tripletex ──

create or replace function public.pipe_tripletex_hugs_kunde(p_nokkel text, p_kundenr integer, p_av text)
returns void
language sql
security definer
set search_path = public
as $$
  insert into public.pipe_tripletex_kunde (kunde_nokkel, kundenr, koblet_av, koblet_at)
  values (p_nokkel, p_kundenr, left(p_av, 254), now())
  on conflict (kunde_nokkel) do update
    set kundenr = excluded.kundenr, koblet_av = excluded.koblet_av, koblet_at = now();
$$;

revoke all on function public.pipe_tripletex_hugs_kunde(text, integer, text) from public, anon, authenticated;
grant execute on function public.pipe_tripletex_hugs_kunde(text, integer, text) to service_role;


-- ═══════════════════════════════════════════════════════════════════
--  Vedlegget: PDF-en på ordren
-- ═══════════════════════════════════════════════════════════════════
--
--   { grunn: "av" | "ikke i koen" | "ingen ordre" | "alt lagt ved" | "opptatt" }
--   { grunn: "ukjent" }        PDF-en KAN liggje ved. Berre med p_overta
--   { ko_id, ordre_id, arva }  rada er teken (laster_opp). arva: eit tidlegare
--                              forsøk kan alt ha lagt ho ved

create or replace function public.pipe_tripletex_vedlegg_ta(p_invoice_id uuid, p_overta boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  k public.pipe_tripletex_ko;
  v_arva boolean := false;
begin
  if (select fra_dato from public.pipe_tripletex_innstilling where id) is null then
    return jsonb_build_object('grunn', 'av');
  end if;

  select * into k from public.pipe_tripletex_ko where invoice_id = p_invoice_id for update;
  if not found then
    return jsonb_build_object('grunn', 'ikke i koen');
  end if;
  if k.tripletex_ordre_id is null or k.status not in ('sendt', 'kontrollert') then
    return jsonb_build_object('grunn', 'ingen ordre');
  end if;
  if k.vedlegg_status = 'lagt_ved' then
    return jsonb_build_object('grunn', 'alt lagt ved');
  end if;
  if k.vedlegg_status = 'laster_opp' and k.vedlegg_endret >= now() - interval '5 minutes' then
    return jsonb_build_object('grunn', 'opptatt');
  end if;
  if k.vedlegg_status in ('ukjent', 'laster_opp') then
    if not coalesce(p_overta, false) then
      return jsonb_build_object('grunn', 'ukjent');
    end if;
    v_arva := true;
  end if;

  update public.pipe_tripletex_ko
     set vedlegg_status = 'laster_opp',
         vedlegg_feil = case when v_arva
           then 'Et tidligere forsøk hadde ukjent utfall. PDF-en kan ligge to ganger på ordren: se i Tripletex.'
           else null end,
         vedlegg_endret = now()
   where id = k.id;

  return jsonb_build_object('ko_id', k.id, 'ordre_id', k.tripletex_ordre_id, 'arva', v_arva);
end;
$$;

revoke all on function public.pipe_tripletex_vedlegg_ta(uuid, boolean) from public, anon, authenticated;
grant execute on function public.pipe_tripletex_vedlegg_ta(uuid, boolean) to service_role;

create or replace function public.pipe_tripletex_vedlegg_utfall(p_ko_id uuid, p_status text, p_feil text default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_status not in ('lagt_ved', 'feilet', 'ukjent') then
    raise exception 'Ukjent utfall for vedlegget: %', p_status;
  end if;
  update public.pipe_tripletex_ko
     set vedlegg_status = p_status,
         -- Ein merknad om at det kan liggje to, blir ståande sjølv når det gjekk bra
         vedlegg_feil = case when p_status = 'lagt_ved' then vedlegg_feil else left(p_feil, 500) end,
         vedlegg_endret = now()
   where id = p_ko_id and vedlegg_status = 'laster_opp';
  return found;
end;
$$;

revoke all on function public.pipe_tripletex_vedlegg_utfall(uuid, text, text) from public, anon, authenticated;
grant execute on function public.pipe_tripletex_vedlegg_utfall(uuid, text, text) to service_role;


-- ═══════════════════════════════════════════════════════════════════
--  Vegen ut av «ukjent»: kontoret har sett i Tripletex
-- ═══════════════════════════════════════════════════════════════════
--
-- Fann ordren → kontrollert (låst for alltid; ordre-id-en er valfri, for
-- kontoret ser ordrenummeret, ikkje den interne id-en). Fann han ikkje → venter,
-- og Send blir mogleg att. Éi oppdatering med lovleg status i WHERE, så ho kan
-- ikkje kollidere med edge-funksjonen.

create or replace function public.pipe_tripletex_kontrollert(p_invoice_id uuid, p_fant boolean)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
begin
  if not public.hm_er_kontor() then
    raise exception 'Ingen tilgang til admindelen' using errcode = '42501';
  end if;
  if p_fant is null then
    raise exception 'Svar om ordren finnes i Tripletex';
  end if;

  update public.pipe_tripletex_ko
     set status = case when p_fant then 'kontrollert' else 'venter' end,
         kontrollert_av = coalesce(auth.jwt() ->> 'email', 'ukjent'),
         kontrollert_at = now(),
         endret = now()
   where invoice_id = p_invoice_id
     and (status = 'ukjent_utfall'
          or (status = 'under_sending' and endret < now() - interval '5 minutes'))
  returning status into v_status;

  if v_status is null then
    raise exception 'Grunnlaget venter ikke på kontroll i Tripletex. Last siden på nytt.';
  end if;
  return v_status;
end;
$$;

revoke all on function public.pipe_tripletex_kontrollert(uuid, boolean) from public, anon;
grant execute on function public.pipe_tripletex_kontrollert(uuid, boolean) to authenticated;

-- ══════════════════════════════════════════════════════════════════════
-- 20261202100000_passordbytte_fra_adminbordet.sql
-- ══════════════════════════════════════════════════════════════════════

-- Mellombels passord frå adminbordet.
--
-- Adminbordet set eitt felles mellombels passord på ein tilsett i alle appane,
-- og merkjer kontoen med app_metadata.ma_bytte_passord = true. Det kjenner ikkje
-- system_users, og skal ikkje måtte kjenne kvar app sin tabell. Difor les og
-- nullstiller dei to funksjonane no begge merka: app_metadata-merket frå
-- adminbordet og det gamle i system_users frå opprett-bruker.
--
-- Same namn og signatur som i 20261013100000_passordbytte.sql, så
-- useKravOmNyttPassord og NyttPassord.tsx verkar utan endring.
--
-- Køyrd mot det levande prosjektet 2026-12-02 frå adminbordet
-- (docs/passordbytte/sql/rorlager.sql). Fila her er kopien, så setup-fila og
-- testbasen seier det same som basen.
--
-- app_metadata fordi berre service role kan skrive der: ein brukar kan ikkje
-- setje seg sjølv fri med updateUser({ data }). Funksjon og ikkje
-- user.app_metadata i appen, fordi JWT-en appen held er utferda før
-- adminbordet sette merket, og ikkje blir oppdatert når hm_passord_byttet
-- fjernar det.

create or replace function public.hm_ma_bytte_passord()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select (u.raw_app_meta_data ->> 'ma_bytte_passord')::boolean
       from auth.users u
      where u.id = auth.uid()),
    false
  )
  or coalesce(
    (select s.ma_bytte_passord
       from public.system_users s
      where lower(s.email) = lower(auth.jwt() ->> 'email')
      limit 1),
    false
  )
$$;

create or replace function public.hm_passord_byttet()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    return;
  end if;
  update auth.users
     set raw_app_meta_data = raw_app_meta_data - 'ma_bytte_passord'
   where id = auth.uid()
     and raw_app_meta_data ? 'ma_bytte_passord';
  update public.system_users
     set ma_bytte_passord = false
   where lower(email) = lower(auth.jwt() ->> 'email')
     and ma_bytte_passord;
end
$$;

revoke all on function public.hm_ma_bytte_passord() from public, anon;
revoke all on function public.hm_passord_byttet() from public, anon;
grant execute on function public.hm_ma_bytte_passord() to authenticated;
grant execute on function public.hm_passord_byttet() to authenticated;
