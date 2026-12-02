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
