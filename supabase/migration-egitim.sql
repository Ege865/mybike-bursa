-- My Bike: sürüş eğitimi başvurularını istatistiğe ekler.
-- Supabase > SQL Editor'de bir kez çalıştırın. Mevcut kayıtlar silinmez.

alter table public.analytics_events drop constraint if exists analytics_events_type_check;
alter table public.analytics_events add constraint analytics_events_type_check
  check (type in ('pageview', 'cart_add', 'wa_order', 'wa_appointment', 'wa_contact', 'wa_training'));

create or replace function public.analytics_report(p_from date, p_to date)
returns json
language plpgsql stable security definer set search_path = public
as $$
declare
  t0 timestamptz := (p_from::timestamp at time zone 'Europe/Istanbul');
  t1 timestamptz := ((p_to + 1)::timestamp at time zone 'Europe/Istanbul');
  bucket text := case when p_to - p_from > 62 then 'month' else 'day' end;
  result json;
begin
  if not public.is_admin() then
    raise exception 'yetki yok';
  end if;

  with ev as (
    select *, date_trunc(bucket, created_at at time zone 'Europe/Istanbul')::date as d
    from public.analytics_events
    where created_at >= t0 and created_at < t1
  ),
  wa as (select * from ev where type like 'wa\_%')
  select json_build_object(
    'bucket', bucket,
    'totals', json_build_object(
      'visitors',     (select count(distinct visitor) from ev),
      'sessions',     (select count(distinct session) from ev),
      'pageviews',    (select count(*) from ev where type = 'pageview'),
      'cart_visitors',(select count(distinct visitor) from ev where type = 'cart_add'),
      'cart_adds',    (select count(*) from ev where type = 'cart_add'),
      'wa_visitors',  (select count(distinct visitor) from wa),
      'wa_order',     (select count(distinct visitor) from ev where type = 'wa_order'),
      'wa_appointment',(select count(distinct visitor) from ev where type = 'wa_appointment'),
      'wa_contact',   (select count(distinct visitor) from ev where type = 'wa_contact'),
      'wa_training',  (select count(distinct visitor) from ev where type = 'wa_training'),
      'returning',    (select count(*) from (
                          select visitor from ev group by visitor having count(distinct session) > 1) r)
    ),
    'series', coalesce((
      select json_agg(s order by s.d) from (
        select d,
               count(distinct visitor) as visitors,
               count(*) filter (where type = 'pageview') as pageviews,
               count(distinct visitor) filter (where type like 'wa\_%') as wa
        from ev group by d
      ) s), '[]'::json),
    'pages', coalesce((
      select json_agg(p) from (
        select page, count(*) as views, count(distinct visitor) as visitors
        from ev where type = 'pageview' group by page order by views desc limit 10
      ) p), '[]'::json),
    'products', coalesce((
      select json_agg(p) from (
        select item, count(*) as views, count(distinct visitor) as visitors
        from ev where type = 'pageview' and page = 'urun' and item is not null
        group by item order by views desc limit 10
      ) p), '[]'::json),
    'carted', coalesce((
      select json_agg(p) from (
        select item, count(*) as adds
        from ev where type = 'cart_add' and item is not null
        group by item order by adds desc limit 10
      ) p), '[]'::json)
  ) into result;

  return result;
end $$;
