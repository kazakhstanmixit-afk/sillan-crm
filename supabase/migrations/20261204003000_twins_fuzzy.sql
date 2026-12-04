-- Sillan CRM — 30. Дубли посещённых точек ловятся точнее:
-- • похожие написания названия («Favourite» ↔ «Favorite»);
-- • точка, заведённая торговым на месте под общим названием («СТО», «Шиномонтаж») — дубль точки
--   из базы по тому же адресу, если там она одна.

create or replace function app.same_brand(a text, b text) returns boolean language sql immutable as $$
  select greatest(extensions.word_similarity(app.brand(a), app.brand(b)), extensions.word_similarity(app.brand(b), app.brand(a)),
                  extensions.similarity(app.brand(a), app.brand(b))) >= 0.55
$$;

create or replace function app.has_visited_twin(p_id uuid) returns boolean
language sql stable set search_path = public as $$
  select exists (
    select 1 from public.locations o, public.locations d
     where o.id = p_id and d.id <> o.id
       and exists (select 1 from public.visits v where v.location_id = d.id and v.status = 'done')
       and (
         (o.phones_norm && d.phones_norm
            and ((o.lat is not null and d.lat is not null and app.km(o.lat, o.lng, d.lat, d.lng) <= 0.15)
                 or extensions.similarity(coalesce(o.address_norm, ''), coalesce(d.address_norm, '')) >= 0.6))
         or (o.lat is not null and d.lat is not null and app.km(o.lat, o.lng, d.lat, d.lng) <= 0.06
             and extensions.similarity(coalesce(o.name_norm, ''), coalesce(d.name_norm, '')) >= 0.5)
         or (app.addr_house(coalesce(o.confirmed_address, o.source_address)) = app.addr_house(coalesce(d.confirmed_address, d.source_address))
             and extensions.similarity(app.addr_street(coalesce(o.confirmed_address, o.source_address)),
                                       app.addr_street(coalesce(d.confirmed_address, d.source_address))) >= 0.4
             and (app.same_brand(o.name, d.name)
                  or (d.source = 'manual' and app.brand(d.name) ~* '^(сто|шиномонтаж|шинка|автосервис|кузовной цех|сто [а-яё]+)$'
                      and not exists (select 1 from public.locations x where x.id not in (o.id, d.id) and x.archived_at is null
                            and app.addr_house(coalesce(x.confirmed_address, x.source_address)) = app.addr_house(coalesce(o.confirmed_address, o.source_address))
                            and extensions.similarity(app.addr_street(coalesce(x.confirmed_address, x.source_address)),
                                                      app.addr_street(coalesce(o.confirmed_address, o.source_address))) >= 0.4))))
         or ((coalesce(o.confirmed_address, o.source_address, '') = '' or coalesce(d.confirmed_address, d.source_address, '') = '')
             and o.lat is not null and d.lat is not null and app.km(o.lat, o.lng, d.lat, d.lng) <= 0.3
             and app.same_brand(o.name, d.name))
       ))
$$;
revoke execute on function app.has_visited_twin(uuid) from public, anon;
