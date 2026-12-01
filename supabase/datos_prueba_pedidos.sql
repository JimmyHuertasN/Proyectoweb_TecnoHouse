-- =====================================================================
-- datos_prueba_pedidos.sql
-- Compras ficticias de la tienda para que los reportes y gráficas se vean con datos.
-- SOLO PARA DESARROLLO / DEMOSTRACIÓN: no ejecutarlo en una base con ventas reales.
--
-- Cómo usarlo: Supabase → SQL Editor → pegar este archivo → Run.
-- Requiere catalogo.sql y pedidos.sql ejecutados antes (necesita productos en la tabla).
--
-- Qué genera (fechas relativas a HOY, así siempre caen en "Últimos 6 meses"):
--   - ~130 pedidos repartidos en los últimos 180 días, con tendencia creciente
--     y un pico en noviembre/diciembre (temporada de fin de año).
--   - Pedidos antiguos: casi todos entregados (algunos cancelados).
--   - Últimos 10 días: mezcla de pendientes, confirmados, entregados y cancelados,
--     para que "Pedidos por estado" muestre todas las barras.
--   - 1 a 3 productos por pedido; los productos baratos (cargadores, baterías)
--     se venden más, así el gráfico de ingresos por producto queda variado.
--
-- Qué NO toca: el stock de los productos, los pagos (tabla pagos) ni las cuentas.
--
-- Se puede ejecutar varias veces: primero borra los pedidos de demostración
-- anteriores (los identifica por la nota) y vuelve a crearlos.
-- Para BORRARLOS sin volver a crearlos, ejecuta solo el bloque "1. Limpiar".
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Limpiar pedidos de demostración anteriores (sus líneas se borran en cascada)
-- ---------------------------------------------------------------------
delete from public.pedidos where notas = '[DEMO] Pedido de demostración';

-- ---------------------------------------------------------------------
-- 2. Crear pedidos ficticios
-- ---------------------------------------------------------------------
do $$
declare
    v_nombres text[] := array[
        'Andrés Castillo', 'Valentina Ruiz', 'Santiago Herrera', 'Camila Vargas', 'Julián Ortiz',
        'Daniela Moreno', 'Felipe Cárdenas', 'Laura Jiménez', 'Sebastián Peña', 'Natalia Rojas',
        'Mateo Salazar', 'Isabella Guerrero', 'Nicolás Pineda', 'Sofía Mejía', 'Alejandro Duarte',
        'Mariana Ospina', 'David Romero', 'Paula Acosta', 'Juan Esteban Ríos', 'Carolina Navarro'
    ];
    v_ciudades text[][] := array[
        ['Valledupar', 'Cesar'], ['Valledupar', 'Cesar'], ['Valledupar', 'Cesar'],
        ['Barranquilla', 'Atlántico'], ['Santa Marta', 'Magdalena'], ['Bogotá', 'Cundinamarca'],
        ['Medellín', 'Antioquia'], ['Riohacha', 'La Guajira'], ['Aguachica', 'Cesar']
    ];
    v_productos uuid[];
    v_cantidad_productos int;
    v_dia int;
    v_ritmo numeric;
    v_pedidos_dia int;
    v_creado timestamptz;
    v_actualizado timestamptz;
    v_estado text;
    v_azar numeric;
    v_pedido_id uuid;
    v_lineas int;
    v_producto_id uuid;
    v_ciudad int;
    v_telefono text;
    v_total_creados int := 0;
begin
    perform setseed(0.42); -- mismo resultado cada vez que se ejecuta

    -- Productos ordenados del más barato al más caro: los primeros se venden más.
    select array_agg(id order by precio, nombre) into v_productos from public.productos;
    v_cantidad_productos := coalesce(array_length(v_productos, 1), 0);
    if v_cantidad_productos = 0 then
        raise exception 'No hay productos. Ejecuta antes catalogo.sql.';
    end if;

    for v_dia in reverse 179..0 loop
        -- Ritmo diario: crece de ~0.35 a ~1.1 pedidos/día; fin de año vende más y septiembre menos.
        v_ritmo := 0.35 + 0.75 * (1 - v_dia / 179.0);
        v_ritmo := v_ritmo * case extract(month from now() - make_interval(days => v_dia))
            when 11 then 1.35
            when 12 then 1.5
            when 9 then 0.8
            else 1
        end;
        v_pedidos_dia := floor(v_ritmo + random())::int;

        for i in 1..v_pedidos_dia loop
            -- Hora de compra entre 8:00 y 20:00 (hora de Colombia).
            v_creado := ((date_trunc('day', now() at time zone 'America/Bogota') - make_interval(days => v_dia))
                         + make_interval(mins => 480 + floor(random() * 720)::int)) at time zone 'America/Bogota';
            if v_creado > now() then
                v_creado := now() - make_interval(mins => 5 + floor(random() * 120)::int);
            end if;

            -- Estado según la antigüedad del pedido.
            v_azar := random();
            if v_dia > 10 then
                v_estado := case when v_azar < 0.87 then 'entregado' else 'cancelado' end;
            else
                v_estado := case
                    when v_azar < 0.30 then 'pendiente'
                    when v_azar < 0.58 then 'confirmado'
                    when v_azar < 0.90 then 'entregado'
                    else 'cancelado'
                end;
            end if;

            -- Último cambio: entregado 1 a 4 días después; cancelado el mismo día o al siguiente.
            v_actualizado := case v_estado
                when 'pendiente' then v_creado
                when 'confirmado' then v_creado + make_interval(hours => 1 + floor(random() * 20)::int)
                when 'entregado' then v_creado + make_interval(hours => 24 + floor(random() * 72)::int)
                else v_creado + make_interval(hours => 1 + floor(random() * 30)::int)
            end;
            if v_actualizado > now() then
                -- Un entregado reciente se entregó hace poco; los demás estados no pasan de hoy.
                v_actualizado := now() - make_interval(mins => 10 + floor(random() * 60)::int);
                if v_actualizado < v_creado then v_actualizado := v_creado; end if;
            end if;

            v_ciudad := 1 + floor(random() * array_length(v_ciudades, 1))::int;
            v_telefono := '3' || lpad(floor(random() * 1000000000)::bigint::text, 9, '0');

            insert into public.pedidos (
                usuario_id, cliente_nombre, cliente_telefono, notas,
                direccion_entrega, ciudad_entrega, departamento_entrega, pais_entrega, telefono_receptor,
                estado, total, creado_en, actualizado_en
            )
            values (
                null,
                v_nombres[1 + floor(random() * array_length(v_nombres, 1))::int],
                v_telefono,
                '[DEMO] Pedido de demostración',
                'Calle ' || (1 + floor(random() * 60))::int || ' # ' || (1 + floor(random() * 40))::int || '-' || (1 + floor(random() * 90))::int,
                v_ciudades[v_ciudad][1],
                v_ciudades[v_ciudad][2],
                'CO',
                v_telefono,
                v_estado,
                0,
                v_creado,
                v_actualizado
            )
            returning id into v_pedido_id;

            -- 1 a 3 productos distintos; random()^2 favorece a los primeros (más baratos).
            v_lineas := case when random() < 0.55 then 1 when random() < 0.75 then 2 else 3 end;
            for j in 1..v_lineas loop
                v_producto_id := v_productos[1 + floor(power(random(), 2) * v_cantidad_productos)::int];
                continue when exists (
                    select 1 from public.pedido_items where pedido_id = v_pedido_id and producto_id = v_producto_id
                );
                insert into public.pedido_items (pedido_id, producto_id, producto_nombre, cantidad, precio_unitario)
                select v_pedido_id, p.id, p.nombre,
                       case when p.precio < 100000 then 1 + floor(random() * 3)::int else 1 end,
                       p.precio
                from public.productos as p
                where p.id = v_producto_id;
            end loop;

            update public.pedidos as p
            set total = (select coalesce(sum(i.cantidad * i.precio_unitario), 0)
                         from public.pedido_items as i where i.pedido_id = p.id)
            where p.id = v_pedido_id;

            v_total_creados := v_total_creados + 1;
        end loop;
    end loop;

    raise notice 'Pedidos de demostración creados: %', v_total_creados;
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Resumen para comprobar (aparece en la pestaña Results)
-- ---------------------------------------------------------------------
select
    to_char(date_trunc('month', creado_en at time zone 'America/Bogota'), 'YYYY-MM') as mes,
    count(*) as pedidos,
    count(*) filter (where estado = 'entregado') as entregados,
    count(*) filter (where estado = 'cancelado') as cancelados,
    count(*) filter (where estado in ('pendiente', 'confirmado')) as en_curso,
    sum(total) filter (where estado = 'entregado') as ingresos_entregados
from public.pedidos
where notas = '[DEMO] Pedido de demostración'
group by 1
order by 1;
