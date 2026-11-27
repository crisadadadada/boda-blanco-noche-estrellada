-- ============================================================
-- Boda Alexandra & José — Sistema de invitados
-- Ejecutar completo en Supabase: SQL Editor → New query → Run
-- ============================================================

create table if not exists invitados (
    id uuid primary key default gen_random_uuid(),
    nombre text not null,
    pases int not null default 1 check (pases >= 1 and pases <= 4),
    token text unique not null,
    estado text not null default 'pendiente' check (estado in ('pendiente', 'confirmado', 'no')),
    asistentes int not null default 0 check (asistentes >= 0),
    created_at timestamptz not null default now()
);

alter table invitados enable row level security;

-- El público NO lee la tabla directamente (protegería la lista completa).
-- Solo puede usar las funciones RPC de abajo.
-- Los usuarios autenticados (panel admin) tienen acceso total.
create policy "admin full access" on invitados
    for all to authenticated
    using (true) with check (true);

-- Permisos de tabla para el rol authenticated (el SQL Editor no los concede solo)
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.invitados to authenticated;

-- ---------- Funciones públicas (seguras, solo devuelven 1 invitado) ----------

create or replace function get_invitado(p_token text)
returns table (nombre text, pases int, estado text, asistentes int)
language sql
security definer
set search_path = public
as $$
    select nombre, pases, estado, asistentes
    from invitados
    where token = p_token
    limit 1;
$$;

create or replace function confirmar_asistencia(
    p_token text,
    p_estado text,
    p_asistentes int default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_pases int;
begin
    if p_estado not in ('confirmado', 'no') then
        return jsonb_build_object('ok', false, 'error', 'estado invalido');
    end if;

    select pases into v_pases from invitados where token = p_token;
    if v_pases is null then
        return jsonb_build_object('ok', false, 'error', 'invitado no encontrado');
    end if;

    if p_estado = 'no' then
        p_asistentes := 0;
    elsif p_asistentes < 1 or p_asistentes > v_pases then
        return jsonb_build_object('ok', false, 'error', 'asistentes fuera de rango');
    end if;

    update invitados
    set estado = p_estado,
        asistentes = p_asistentes,
        respondido_at = now()
    where token = p_token;

    return jsonb_build_object('ok', true);
end;
$$;

-- ---------- Fecha de respuesta del invitado ----------
-- Solo la llena confirmar_asistencia (el RSVP del invitado).
-- Las ediciones manuales del panel NO la modifican.
alter table invitados add column if not exists respondido_at timestamptz;

-- ---------- Datos iniciales (20 invitados del Excel) ----------

insert into invitados (nombre, pases, token) values
    ('Casto Quenta y Sra',        2, 'k7m2xq'),
    ('Marco Rivas y Sra',         2, 'p4w8zb'),
    ('Esteban Quenta y Sra',      2, 't9r3vn'),
    ('Rolando Quenta',            2, 'j6h1yc'),
    ('Sergio Aliaga y Sra',       2, 'f2d8sk'),
    ('Alex Aliaga',               1, 'm5n7qw'),
    ('Wilma Aliaga',              1, 'b3v9xt'),
    ('Aurelio Aliaga y Sra',      2, 'h8c4rz'),
    ('Telesforo Aliaga',          1, 'd1g6lp'),
    ('Sofia Catari',              2, 's2k9mw'),
    ('Elsi y Esposo',             2, 'q5t7yn'),
    ('Antonio Riveros y Sra',     2, 'w4j8hf'),
    ('Brian Riveros',             1, 'z6x3vb'),
    ('Marco Riveros y Sra',       2, 'n8r2qc'),
    ('Laura Riveros',             2, 'l5p9dt'),
    ('Guadalupe Coyo',            1, 'y7h4gm'),
    ('Teresa Saavedra',           2, 'c1v6sk'),
    ('Fernando Barrientos y Sra', 1, 'f9d3wb'),
    ('Nely Loza',                 2, 'k4m8tq'),
    ('Vicente Saavedra y Sra',    2, 'p2x7hz');
