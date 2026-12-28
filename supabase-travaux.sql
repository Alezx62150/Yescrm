-- YES CRM : demandes de travaux des locataires (formulaire public signaler.html)
-- A coller dans Supabase > SQL Editor, puis cliquer sur Run.

create table if not exists public.crm_travaux (
  id uuid primary key,
  created_at timestamptz not null default now(),
  prenom text, nom text, tel text, email text,
  adresse text, logement text, nature text,
  urgent boolean not null default false,
  description text, dispo text,
  photos text[] not null default '{}',
  statut text not null default 'nouveau',
  note text,
  rapport jsonb
);
alter table public.crm_travaux enable row level security;
drop policy if exists "travaux equipe" on public.crm_travaux;
create policy "travaux equipe" on public.crm_travaux for all to authenticated using (true) with check (true);

-- Le formulaire public n'a PAS le droit de lire la table : il passe uniquement par cette fonction.
create or replace function public.travaux_creer(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid := (p->>'id')::uuid;
  v_photos text[] := '{}';
  x text;
begin
  if coalesce(trim(p->>'nom'),'') = '' or coalesce(trim(p->>'tel'),'') = '' or coalesce(trim(p->>'adresse'),'') = '' then
    raise exception 'champs obligatoires manquants';
  end if;
  if length(coalesce(p->>'description','')) > 4000 then raise exception 'description trop longue'; end if;
  if jsonb_typeof(p->'photos') = 'array' then
    for x in select jsonb_array_elements_text(p->'photos') loop
      if x like 'req/' || v_id::text || '/%' and length(x) < 120 and array_length(v_photos,1) is distinct from 6 then
        v_photos := v_photos || x;
      end if;
    end loop;
  end if;
  insert into public.crm_travaux(id, prenom, nom, tel, email, adresse, logement, nature, urgent, description, dispo, photos)
  values (v_id, left(p->>'prenom',80), left(p->>'nom',80), left(p->>'tel',40), left(p->>'email',120),
          left(p->>'adresse',200), left(p->>'logement',120), left(p->>'nature',80),
          coalesce((p->>'urgent')::boolean,false), left(p->>'description',4000), left(p->>'dispo',300), v_photos);
  return v_id;
end $$;
revoke all on function public.travaux_creer(jsonb) from public;
grant execute on function public.travaux_creer(jsonb) to anon, authenticated;

-- Dossier prive pour les photos : le public peut seulement DEPOSER, l'equipe peut lire et supprimer.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('travaux', 'travaux', false, 6291456, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set file_size_limit = 6291456, allowed_mime_types = array['image/jpeg','image/png','image/webp'];
drop policy if exists "travaux depot" on storage.objects;
create policy "travaux depot" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'travaux' and name like 'req/%');
drop policy if exists "travaux lecture" on storage.objects;
create policy "travaux lecture" on storage.objects for select to authenticated using (bucket_id = 'travaux');
drop policy if exists "travaux suppression" on storage.objects;
create policy "travaux suppression" on storage.objects for delete to authenticated using (bucket_id = 'travaux');
