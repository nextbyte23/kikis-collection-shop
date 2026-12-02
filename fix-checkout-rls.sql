-- =========================================================================
-- fix-checkout-rls.sql  (versión solo CREATE POLICY — no dispara la advertencia
--                        "operaciones destructivas" del SQL Editor de Supabase)
-- -------------------------------------------------------------------------
-- Corrige el error HTTP 401 al crear un pedido durante el checkout.
--
-- PROBLEMA:
--   El checkout llama a window.KikiDB.createOrder() (supabase-client.js) que
--   hace:  sb.from('orders').insert(row).select().single()
--   usando la ANON KEY (cliente invitado, sin login). Si RLS está activado en
--   `orders` y NO hay una política de INSERT para anon/authenticated, el
--   insert se rechaza → 401 y el pago nunca arranca.
--
-- CÓMO USARLO:
--   1. Supabase Dashboard → SQL Editor → New query
--   2. Pega este archivo completo y ejecuta (Run).
--      (Solo contiene sentencias CREATE POLICY, así que no debe mostrar la advertencia
--       de "operaciones destructivas".)
--   3. Vuelve a probar el checkout.
--
-- NOTA: las políticas se crean con nombres únicos (prefijo "checkout_fix_").
--   Si ya tenías políticas con otros nombres que hacen lo mismo, quedan ambas
--   (en Postgres las políticas se combinan con OR, es inofensivo). Si alguna
--   choca por nombre idéntico, el CREATE fallará solo para esa y te lo dirá.
--
-- REQUIERE:
--   - Tabla `orders` y `order_items` ya creadas.
--   - Tabla `profiles` con columna `role` ('admin' | 'customer').
--   - RLS habilitado en `orders` y `order_items`
--     (Database → Tables → orders → "Row Level Security" activado).
-- =========================================================================

-- ────────────────────────────────────────────────────────────────────────
-- TABLA: orders
-- ────────────────────────────────────────────────────────────────────────

-- (1) Invitados y clientes autenticados pueden CREAR su pedido (checkout).
create policy "checkout_fix_cliente_crea_pedido"
  on public.orders for insert
  to anon, authenticated
  with check (true);

-- (2) El cliente autenticado lee SOLO sus propios pedidos.
create policy "checkout_fix_cliente_lee_sus_pedidos"
  on public.orders for select
  to authenticated
  using (customer_id = auth.uid());

-- (2b) ⚠️ OPCIONAL — SOLO si permites compra como INVITADO (sin cuenta).
--     El método .insert().select().single() necesita permiso de SELECT para
--     devolver el id del pedido recién creado. Para un invitado (auth.uid()
--     es null) la fila insertada tiene customer_id = null, por eso la política
--     deja leer SOLO los pedidos con customer_id null.
--
--     TRADE-OFF DE PRIVACIDAD: cualquier visitante anónimo podría leer los
--     pedidos de otros invitados (nombre, email, teléfono, dirección, total).
--     Si NO quieres ese riesgo, NO actives esta política y exige login en el
--     checkout (los clientes se registran con signUpCustomer antes de pagar).
--
--     Para activarla, descomenta el bloque siguiente:
-- create policy "checkout_fix_invitado_lee_pedidos_sin_usuario"
--   on public.orders for select
--   to anon
--   using (customer_id is null);

-- (3) Admin: acceso total a orders.
create policy "checkout_fix_admin_orders_all"
  on public.orders for all
  to authenticated
  using (
    exists (select 1 from public.profiles p
            where p.id = auth.uid() and p.role = 'admin')
  )
  with check (
    exists (select 1 from public.profiles p
            where p.id = auth.uid() and p.role = 'admin')
  );

-- ────────────────────────────────────────────────────────────────────────
-- TABLA: order_items
-- ────────────────────────────────────────────────────────────────────────

-- (4) Invitados y clientes pueden insertar los items de su pedido.
create policy "checkout_fix_cliente_crea_items"
  on public.order_items for insert
  to anon, authenticated
  with check (true);

-- (5) El cliente autenticado lee los items de SUS pedidos (vía el pedido padre).
create policy "checkout_fix_cliente_lee_items"
  on public.order_items for select
  to authenticated
  using (
    exists (select 1 from public.orders o
            where o.id = order_items.order_id
              and o.customer_id = auth.uid())
  );

-- (5b) ⚠️ OPCIONAL — ídem (2b): solo si permites compra como INVITADO.
--      Permite a un invitado leer los items de pedidos sin usuario (customer_id null).
-- create policy "checkout_fix_invitado_lee_items_sin_usuario"
--   on public.order_items for select
--   to anon
--   using (
--     exists (select 1 from public.orders o
--             where o.id = order_items.order_id
--               and o.customer_id is null)
--   );

-- (6) Admin: acceso total a order_items.
create policy "checkout_fix_admin_items_all"
  on public.order_items for all
  to authenticated
  using (
    exists (select 1 from public.profiles p
            where p.id = auth.uid() and p.role = 'admin')
  )
  with check (
    exists (select 1 from public.profiles p
            where p.id = auth.uid() and p.role = 'admin')
  );

-- ────────────────────────────────────────────────────────────────────────
-- VERIFICACIÓN rápida (opcional, ejecuta después en otra pestaña del SQL Editor):
--   select tablename, policyname, cmd, roles from pg_policies
--   where schemaname='public' and tablename in ('orders','order_items')
--   order by tablename, policyname;
-- =========================================================================
