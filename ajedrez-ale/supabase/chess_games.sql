-- ============================================================================
-- AjedrezAle (Arya ♥ Morgana) — Fase 2: Tabla multijugador en Supabase
-- Copia y pega este script completo en: Supabase Dashboard -> SQL Editor -> Run
-- ============================================================================

-- Extensión para gen_random_uuid() (habilitada por defecto en Supabase)
create extension if not exists pgcrypto;

-- 1. Tabla principal de partidas
create table if not exists public.chess_games (
    id uuid primary key default gen_random_uuid(),
    room_code text not null unique,
    board_state text not null default 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    current_turn text not null default 'white'
        check (current_turn in ('white', 'black')),
    last_move text not null default '',
    status text not null default 'waiting'
        check (status in ('waiting', 'playing', 'checkmate', 'stalemate', 'draw')),
    move_count integer not null default 0,
    updated_at timestamptz not null default now()
);

-- Índice rápido por código de sala (redundante con unique, útil como referencia explícita)
create index if not exists idx_chess_games_room_code on public.chess_games (room_code);

-- 2. Trigger para actualizar updated_at automáticamente en cada movimiento (PATCH)
create or replace function public.set_chess_games_updated_at()
returns trigger
language plpgsql
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists trg_chess_games_updated_at on public.chess_games;
create trigger trg_chess_games_updated_at
before update on public.chess_games
for each row
execute function public.set_chess_games_updated_at();

-- 3. Row Level Security (RLS): habilitado y permisivo para rol anon
-- (Juego privado para 2 personas sin cuentas ni login)
alter table public.chess_games enable row level security;

drop policy if exists "chess_games_anon_select" on public.chess_games;
create policy "chess_games_anon_select"
on public.chess_games
for select
to anon
using (true);

drop policy if exists "chess_games_anon_insert" on public.chess_games;
create policy "chess_games_anon_insert"
on public.chess_games
for insert
to anon
with check (true);

drop policy if exists "chess_games_anon_update" on public.chess_games;
create policy "chess_games_anon_update"
on public.chess_games
for update
to anon
using (true)
with check (true);
