create table public.omux_workspace_templates (
    owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
    name text not null check (char_length(name) between 1 and 120),
    layout jsonb not null check (jsonb_typeof(layout) = 'object' and octet_length(layout::text) <= 32768),
    primary key (owner_id, name)
);
alter table public.omux_workspace_templates enable row level security;
revoke all on public.omux_workspace_templates from public, anon, authenticated;
grant select, insert, update, delete on public.omux_workspace_templates to authenticated;
create policy own_omux_workspace_templates on public.omux_workspace_templates
    for all to authenticated
    using (owner_id = (select auth.uid()))
    with check (owner_id = (select auth.uid()));
